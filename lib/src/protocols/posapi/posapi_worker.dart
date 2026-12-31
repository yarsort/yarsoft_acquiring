/// Printec POSAPI 1.31 section 6.2. The component supplies its constants.
/// This worker owns one COM instance and never receives executable text.
const posApiWorker = r'''
$ErrorActionPreference='Stop'
$encoding=[Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding=$encoding
function Reply($item) {
  [Console]::WriteLine((ConvertTo-Json -InputObject $item -Compress -Depth 4))
}
$api=$null
$opened=$false
$phase='component'
try {
  $api=New-Object -ComObject CardPay.PosApi
  $phase='interfaceMismatch'
  $actions=@{payment='ACTION_PAYMENT';returnPayment='ACTION_RETURN';status='ACTION_STATUS';interrupt='ACTION_BREAK';test='ACTION_TEST';info='ACTION_POS_INFO';hostCount='ACTION_HOST_COUNT';hostInfo='ACTION_HOST_INFO';txnCount='ACTION_TRN_COUNT';txnInfo='ACTION_TRN_INFO';copy='ACTION_COPY_RECEIPT'}
  $responses=@{timeout='RESP_TIMEOUT';message='RESP_MESSAGE';identifier='RESP_IDENTIFIER';keepAlive='RESP_KEEPALIVE';confirm='RESP_CONFIRM';decline='RESP_DECLINE';interrupted='RESP_BREAK';wrongMac='RESP_WRONG_MAC'}
  $codes=@{}
  foreach($key in $responses.Keys){
    $name=$responses[$key]
    $value=$api.$name
    if($null -eq $value){throw 'missing'}
    $codes.Add([int]$value,$key)
  }
  foreach($name in $actions.Values){
    if($null -eq $api.$name){throw 'missing'}
  }
  Reply @{ok=$true;bits=[IntPtr]::Size*8}
  while($null -ne ($line=$reader.ReadLine())){
    $phase='protocol'
    $req=ConvertFrom-Json -InputObject $line
    if($req.cmd -eq 'close'){break}
    if($req.cmd -eq 'open' -and !$opened){
      $phase='port'
      if(!$api.pos_open([string]$req.address,'')){throw 'open'}
      $opened=$true
      Reply @{ok=$true}
      continue
    }
    if(!$opened){throw 'closed'}
    switch($req.cmd){
      'set' {
        $name=[string]$req.name
        if($name -notin 'POS_AMOUNT','POS_CURRENCY','POS_MERCHANT_ID','POS_TRANS_ID','POS_TRANS_CODE','POS_TRANS_RECORD','POS_HOST_RECORD','POS_TRANS_RECEIPT'){throw 'field'}
        if(!$api.pos_set($api.$name,[string]$req.value)){throw 'set'}
        Reply @{ok=$true}
      }
      'send' {
        $name=$actions[[string]$req.action]
        if(!$name -or !$api.pos_send([int]$api.$name)){throw 'send'}
        Reply @{ok=$true}
      }
      'receive' {
        $code=[int]$api.pos_receive([int]$req.ms)
        $kind=$codes[$code]
        if(!$kind){$kind='unexpected'}
        $keys=@()
        if($kind -in 'message','identifier'){$keys=@('POS_MSG_BREAK','POS_TRANS_ID','POS_MSG_BODY')}
        if($kind -eq 'decline'){$keys=@('POS_STATUS','POS_PRINT')}
        if($kind -eq 'confirm'){$keys=@('POS_TRANS_ID','POS_AMOUNT','POS_MERCHANT_ID','POS_CURRENCY','POS_DATE_TIME','POS_TRANS_CODE','POS_TRANS_APPROVAL','POS_TRANS_RECEIPT','POS_TERMINAL_ID','POS_CARD_PAN','POS_PRINT','POS_DATA','POS_SERIAL_NUMBER','POS_SOFT_VER','POS_HOST_NAME','POS_TRANS_ACTION_NAME')}
        $fields=@{}
        if($kind -eq 'confirm'){
          foreach($optional in 'POS_BANK_ACQUIRER','POS_CARD_PAYMENT_SYS'){
            try {
              [object]$value=$null
              if($api.pos_get($api.$optional,[ref]$value)){$fields[$optional]=[string]$value}
            } catch {}
          }
        }
        foreach($name in $keys){
          [object]$val=$null
          if($api.pos_get($api.$name,[ref]$val)){
            if($name -eq 'POS_CARD_PAN'){
              if([string]$val -match '([0-9]{4})$'){$fields[$name]=$Matches[1]}
            }else{$fields[$name]=[string]$val}
          }
        }
        Reply @{ok=$true;kind=$kind;fields=$fields}
      }
      default {throw 'unknown'}
    }
  }
} catch {
  if($phase -eq 'component'){
    $hr=$_.Exception.HResult
    if($hr -eq -2147221164){$phase='unregistered'}
    if($hr -eq -2147024770){$phase='missingModule'}
  }
  Reply @{ok=$false;error=$phase}
} finally {
  if($opened){try{[void]$api.pos_close()}catch{}}
  if($api){[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($api)}
}
''';
