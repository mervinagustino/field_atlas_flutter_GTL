import 'dart:convert';

class ScannerTelemetry {
  const ScannerTelemetry({
    required this.sequence,
    required this.deviceId,
    required this.firmwareVersion,
    required this.displayView,
    required this.displayViewSupported,
    required this.magSensor,
    required this.signalPct,
    required this.anomalyPct,
    required this.targetHit,
    required this.targetLocked,
    required this.mode,
    required this.profileId,
    required this.profileName,
    required this.profileColor,
    required this.rxEnvelopeMv,
    required this.rxExcessMv,
    required this.magXG,
    required this.magYG,
    required this.magZG,
    required this.magDeltaG,
    required this.magDeltaNT,
    required this.frequencyHz,
    required this.txEnabled,
    required this.dutyPct,
    required this.digitalGain,
    required this.thresholdMv,
    required this.ads1256Pga,
    required this.resistivityReference,
    required this.classifiedProfileId,
    required this.similarityPct,
    required this.scanMode,
    required this.manualScanActive,
    required this.magBaselineValid,
    required this.rxAdcSource,
    required this.ads1256Available,
    required this.rxReadingValid,
    required this.receiverBaselineValid,
    required this.settingsVersion,
    required this.scanActive,
    required this.magThresholdG,
    required this.sampleRangeValid,
    required this.sampleRangeMatch,
    required this.sampleCount,
    required this.rxMinMv,
    required this.rxMaxMv,
    required this.magMinNT,
    required this.magMaxNT,
    this.markEventCounter,
  });

  final int sequence;
  final String deviceId,
      firmwareVersion,
      displayView,
      magSensor,
      mode,
      profileName,
      profileColor,
      scanMode,
      rxAdcSource;
  final int profileId, frequencyHz, dutyPct, thresholdMv, ads1256Pga;
  final int settingsVersion, sampleCount;
  final int? signalPct,
      anomalyPct,
      classifiedProfileId,
      similarityPct,
      markEventCounter;
  final bool displayViewSupported;
  final bool targetHit,
      targetLocked,
      txEnabled,
      manualScanActive,
      magBaselineValid,
      ads1256Available,
      rxReadingValid,
      receiverBaselineValid,
      sampleRangeValid,
      sampleRangeMatch;
  final bool scanActive;
  final double rxEnvelopeMv, digitalGain;
  final double? rxExcessMv,
      magXG,
      magYG,
      magZG,
      magDeltaG,
      magDeltaNT,
      magThresholdG,
      resistivityReference,
      rxMinMv,
      rxMaxMv,
      magMinNT,
      magMaxNT;

  bool get supportsV82Settings => settingsVersion >= 2;
  bool get supportsV83Settings => settingsVersion >= 3;

  static ScannerTelemetry? tryParse(String line) {
    try {
      final raw = Map<String, dynamic>.from(jsonDecode(line) as Map);
      if (raw['protocolVersion'] != 1) return null;
      return ScannerTelemetry(
        sequence: _integer(raw['seq']) ?? 0,
        deviceId: _text(raw['deviceId'], 'ESP32'),
        firmwareVersion: _text(raw['firmwareVersion'], 'unknown'),
        displayView: _validDisplayView(raw['displayView']),
        displayViewSupported: const {
          'WAVE',
          'BAR',
          'GAUGE',
        }.contains(raw['displayView']),
        magSensor: _text(raw['magSensor'], 'NONE'),
        signalPct: _integer(raw['signalPct']),
        anomalyPct: _integer(raw['anomalyPct']),
        targetHit: raw['targetHit'] == true,
        targetLocked: raw['targetLocked'] == true,
        mode: _text(raw['mode'], '—'),
        profileId: _integer(raw['profileId']) ?? 0,
        profileName: _text(raw['profileName'], '—'),
        profileColor: _text(raw['profileColor'], '#42D6C3'),
        rxEnvelopeMv: _number(raw['rxEnvelopeMv']) ?? 0,
        rxExcessMv: _number(raw['rxExcessMv']),
        magXG: _number(raw['magXG']),
        magYG: _number(raw['magYG']),
        magZG: _number(raw['magZG']),
        magDeltaG: _number(raw['magDeltaG']),
        magDeltaNT: _number(raw['magDeltaNT']),
        frequencyHz: _integer(raw['frequency']) ?? 0,
        txEnabled: raw['txEnabled'] == true,
        dutyPct: _integer(raw['dutyPct']) ?? 0,
        digitalGain: _number(raw['digitalGain']) ?? 1,
        thresholdMv: _integer(raw['rxThresholdMv']) ?? 60,
        ads1256Pga: _integer(raw['ads1256Pga']) ?? 1,
        resistivityReference: _number(raw['resistivityReference']),
        classifiedProfileId: _integer(raw['classifiedProfileId']),
        similarityPct: _integer(raw['similarityPct']),
        scanMode: _text(raw['scanMode'], 'STANDARD'),
        manualScanActive: raw['manualScanActive'] == true,
        magBaselineValid: raw['magBaselineValid'] == true,
        rxAdcSource: _text(raw['rxAdcSource'], 'UNKNOWN'),
        ads1256Available: raw['ads1256Available'] == true,
        rxReadingValid: raw['rxReadingValid'] == true,
        receiverBaselineValid: raw['receiverBaselineValid'] == true,
        settingsVersion: _integer(raw['settingsVersion']) ?? 0,
        scanActive: raw['scanActive'] == true,
        magThresholdG: _number(raw['magThresholdG']),
        sampleRangeValid: raw['sampleRangeValid'] == true,
        sampleRangeMatch: raw['sampleRangeMatch'] == true,
        sampleCount: _integer(raw['sampleCount']) ?? 0,
        rxMinMv: _number(raw['rxMinMv']),
        rxMaxMv: _number(raw['rxMaxMv']),
        magMinNT: _number(raw['magMinNT']),
        magMaxNT: _number(raw['magMaxNT']),
        markEventCounter: _integer(raw['markEventCounter']),
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
    'protocolVersion': 1,
    'settingsVersion': settingsVersion,
    'seq': sequence,
    'deviceId': deviceId,
    'firmwareVersion': firmwareVersion,
    'displayView': displayView,
    'displayViewSupported': displayViewSupported,
    'magSensor': magSensor,
    'signalPct': signalPct,
    'anomalyPct': anomalyPct,
    'targetHit': targetHit,
    'targetLocked': targetLocked,
    'mode': mode,
    'profileId': profileId,
    'profileName': profileName,
    'profileColor': profileColor,
    'rxEnvelopeMv': rxEnvelopeMv,
    'rxExcessMv': rxExcessMv,
    'magXG': magXG,
    'magYG': magYG,
    'magZG': magZG,
    'magDeltaG': magDeltaG,
    'magDeltaNT': magDeltaNT,
    'frequency': frequencyHz,
    'txEnabled': txEnabled,
    'dutyPct': dutyPct,
    'digitalGain': digitalGain,
    'rxThresholdMv': thresholdMv,
    'ads1256Pga': ads1256Pga,
    'resistivityReference': resistivityReference,
    'classifiedProfileId': classifiedProfileId,
    'similarityPct': similarityPct,
    'scanMode': scanMode,
    'manualScanActive': manualScanActive,
    'magBaselineValid': magBaselineValid,
    'rxAdcSource': rxAdcSource,
    'ads1256Available': ads1256Available,
    'rxReadingValid': rxReadingValid,
    'receiverBaselineValid': receiverBaselineValid,
    'scanActive': scanActive,
    'magThresholdG': magThresholdG,
    'sampleRangeValid': sampleRangeValid,
    'sampleRangeMatch': sampleRangeMatch,
    'sampleCount': sampleCount,
    'rxMinMv': rxMinMv,
    'rxMaxMv': rxMaxMv,
    'magMinNT': magMinNT,
    'magMaxNT': magMaxNT,
    'markEventCounter': markEventCounter,
  };
}

int? _integer(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value');

double? _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value');

String _text(dynamic value, String fallback) =>
    value is String && value.isNotEmpty ? value : fallback;

String _validDisplayView(dynamic value) =>
    value == 'BAR' || value == 'GAUGE' || value == 'WAVE' ? value : 'WAVE';
