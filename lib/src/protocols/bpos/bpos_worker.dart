/// ECRCommX is an in-process 32-bit ActiveX server. Commands arrive through the private worker pipe.
/// No request data is interpolated into the command line.
const bposWorker = r'''
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$encoding=[Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding=$encoding

function Send-Event($item) {
  [Console]::WriteLine((ConvertTo-Json -InputObject $item -Compress -Depth 4))
}
function Wait-Terminal([bool]$financial=$false) {
  $last=-1
  $canceled=$false
  while ($terminal.LastResult -eq 2) {
    if ($financial) {
      $code=[int]$terminal.LastStatMsgCode
      if ($last -ne $code) {
        Send-Event @{event='progress';code=$code}
        $last=$code
      }
      if (!$canceled -and $cancelTask.IsCompleted -and $cancelTask.Result -eq 'interrupt') {
        $canceled=$true
        $terminal.Cancel()
        Send-Event @{event='interrupted'}
      }
    }
    Start-Sleep -Milliseconds 80
  }
  return ($terminal.LastResult -eq 0)
}
function Read-Fields {
  $fields=@{}
  foreach ($key in 'Amount','InvoiceNum','AuthCode','rrn','TerminalID','MerchantID','DateTime','IssuerName','EntryMode','TxnType','TrnStatus','ResponseCode') {
    try { $fields[$key]=[string]$terminal.$key } catch {}
  }
  try {
    $number=[string]$terminal.pan
    if ($number -match '([0-9]{4})$') { $fields.last4=$Matches[1] }
  } catch {}
  return $fields
}
function Read-Slip {
  if ($terminal.PSObject.Properties['Receipt']) { return [string]$terminal.Receipt }
  return [string]$terminal.ReceiptSlip
}
$terminal=$null
$opened=$false
try {
  $req=ConvertFrom-Json -InputObject $reader.ReadLine()
  $terminal=New-Object -ComObject ECRCommX.BPOS1Lib
  if ($req.action -eq 'probe') {
    Send-Event @{event='probe';bits=[IntPtr]::Size*8;tcp=($null -ne $terminal.PSObject.Methods['CommOpenTCP']);receipt=($null -ne $terminal.PSObject.Properties['Receipt'])}
    return
  }
  if ($req.host) {
    if (!$terminal.PSObject.Methods['CommOpenTCP']) { Send-Event @{event='unsupported'}; return }
    $terminal.CommOpenTCP([string]$req.host,[string]$req.port)
  } else {
    $terminal.CommOpen([byte]$req.port,[int]$req.baud)
  }
  $opened=$true
  if (!(Wait-Terminal)) { throw 'open' }
  switch ($req.action) {
    'last' {
      $terminal.GetTxnNum()
      if (!(Wait-Terminal)) {throw 'count'}
      $count=[uint32]$terminal.TxnNum
      if ($count -eq 0) {Send-Event @{event='empty'};return}
      $terminal.GetTxnDataByOrder($count)
      if (!(Wait-Terminal)) {throw 'lookup'}
      Send-Event @{event='last';fields=(Read-Fields)}
    }
    'slip' {
      if ($req.invoice) {
        $terminal.ReqReceiptByInv([uint32]$req.invoice,[byte]$req.merchant)
      } else { $terminal.ReqCurrReceipt() }
      if (!(Wait-Terminal)) {throw 'slip'}
      Send-Event @{event='slip';text=(Read-Slip)}
    }
    'payment' {
      Send-Event @{event='ready'}
      if ($reader.ReadLine() -ne 'start') {return}
      $cancelTask=$reader.ReadLineAsync()
      if ($req.refund) {
        $terminal.Refund([uint32]$req.amount,[uint32]0,[byte]$req.merchant,[string]$req.rrn)
      } else {
        $terminal.Purchase([uint32]$req.amount,[uint32]0,[byte]$req.merchant)
      }
      $ok=Wait-Terminal $true
      $errorCode=[int]$terminal.LastErrorCode
      $fields=Read-Fields
      if ($ok) {
        if ([long]$fields.Amount -ne $req.amount) {throw 'amount'}
        $terminal.Confirm()
        if (!(Wait-Terminal)) {throw 'confirm'}
        Send-Event @{event='confirmed';fields=$fields}
      } elseif ($errorCode -eq 4) {
        Send-Event @{event='rejected';fields=$fields}
      } else { throw 'unknown' }
      try {
        $terminal.ReqCurrReceipt()
        if (Wait-Terminal) {Send-Event @{event='slip';text=(Read-Slip)}}
      } catch {}
    }
    default {throw 'unsupported'}
  }
} catch {
  Send-Event @{event='failure'}
} finally {
  if ($opened) {try {$terminal.CommClose()} catch {}}
  if ($terminal) {[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($terminal)}
}
''';
