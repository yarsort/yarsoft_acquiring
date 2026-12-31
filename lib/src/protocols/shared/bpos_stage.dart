import '../../models/control.dart';

/// B-POS1 LastStatMsgCode and ECR 1.0.0.7 sections 6.2, 6.7 and 6.8. Progress never determines approval.
AcquiringStage bposStage(Object? code) => switch (code.toString()) {
  '1' => AcquiringStage.cardRead,
  '2' => AcquiringStage.chipCard,
  '3' => AcquiringStage.authorizing,
  '4' => AcquiringStage.cashierAction,
  '5' => AcquiringStage.printing,
  '6' || '12' || '13' || '14' => AcquiringStage.enterPin,
  '7' => AcquiringStage.cardRemoved,
  '8' => AcquiringStage.selectApplication,
  '9' => AcquiringStage.waitingForCard,
  '10' || '11' => AcquiringStage.processing,
  _ => AcquiringStage.progressUnavailable,
};
