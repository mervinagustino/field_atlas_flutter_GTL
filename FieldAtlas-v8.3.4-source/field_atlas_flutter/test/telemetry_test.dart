import 'dart:convert';

import 'package:field_atlas_companion/models/survey_repository.dart';
import 'package:field_atlas_companion/models/telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ScannerTelemetry', () {
    test('parses ADS1256 standard TX/RX telemetry and health flags', () {
      const line =
          '{"protocolVersion":1,"seq":8,"deviceId":"AA01","firmwareVersion":"v8.1.2","displayView":"GAUGE","magSensor":"RM3100-SPI","magXG":0.12,"magYG":-0.01,"magZG":0.88,"magDeltaG":0.04,"rxEnvelopeMv":723.0,"rxExcessMv":48.0,"signalPct":67,"anomalyPct":31,"targetHit":true,"mode":"NON-FERROUS","profileId":0,"profileName":"Gold","profileColor":"#FFD700","frequency":10000,"txEnabled":true,"dutyPct":10,"digitalGain":1.5,"rxThresholdMv":80,"classifiedProfileId":0,"similarityPct":84,"scanMode":"STANDARD","manualScanActive":false,"magBaselineValid":true,"receiverBaselineValid":true,"rxReadingValid":true,"rxAdcSource":"ADS1256","ads1256Available":true,"surveyArmed":true,"markEventCounter":5}';
      final state = ScannerTelemetry.tryParse(line);
      expect(state, isNotNull);
      expect(state!.magSensor, 'RM3100-SPI');
      expect(state.displayView, 'GAUGE');
      expect(state.displayViewSupported, isTrue);
      expect(state.signalPct, 67);
      expect(state.profileName, 'Gold');
      expect(state.similarityPct, 84);
      expect(state.targetHit, isTrue);
      expect(state.scanMode, 'STANDARD');
      expect(state.txEnabled, isTrue);
      expect(state.rxAdcSource, 'ADS1256');
      expect(state.ads1256Available, isTrue);
      expect(state.rxReadingValid, isTrue);
      expect(state.receiverBaselineValid, isTrue);
      expect(state.markEventCounter, 5);
    });

    test(
      'supports manual magnetometer data and safe older-firmware defaults',
      () {
        final manual = ScannerTelemetry.tryParse(
          '{"protocolVersion":1,"magSensor":"MMC5983MA","magXG":0.1,"magDeltaG":0.02,"signalPct":44,"scanMode":"MANUAL_MAG","manualScanActive":true,"magBaselineValid":true,"receiverBaselineValid":false,"rxReadingValid":false,"rxAdcSource":"ADS1256","ads1256Available":true}',
        );
        expect(manual, isNotNull);
        expect(manual!.scanMode, 'MANUAL_MAG');
        expect(manual.magBaselineValid, isTrue);
        expect(manual.txEnabled, isFalse);

        final oldFirmware = ScannerTelemetry.tryParse(
          '{"protocolVersion":1,"magSensor":"NONE","magXG":null,"magDeltaG":null,"signalPct":null,"anomalyPct":null}',
        );
        expect(oldFirmware, isNotNull);
        expect(oldFirmware!.magXG, isNull);
        expect(oldFirmware.displayView, 'WAVE');
        expect(oldFirmware.displayViewSupported, isFalse);
        expect(oldFirmware.signalPct, isNull);
        expect(oldFirmware.scanMode, 'STANDARD');
        expect(oldFirmware.manualScanActive, isFalse);
        expect(oldFirmware.rxAdcSource, 'UNKNOWN');
        expect(oldFirmware.ads1256Available, isFalse);
        expect(oldFirmware.receiverBaselineValid, isFalse);
        expect(oldFirmware.markEventCounter, isNull);
        expect(ScannerTelemetry.tryParse('{"protocolVersion":2}'), isNull);
        expect(ScannerTelemetry.tryParse('not json'), isNull);
      },
    );

    test(
      'parses v8.2 settings capability and serializes wire keys symmetrically',
      () {
        final state = ScannerTelemetry.tryParse(
          '{"protocolVersion":1,"settingsVersion":2,"seq":19,"displayView":"WAVE","frequency":12500,"dutyPct":12,"digitalGain":1.4,"rxThresholdMv":75,"magThresholdG":0.045,"scanActive":true,"scanMode":"STANDARD","txEnabled":true,"receiverBaselineValid":true,"rxReadingValid":true}',
        );
        expect(state, isNotNull);
        expect(state!.supportsV82Settings, isTrue);
        expect(state.scanActive, isTrue);
        expect(state.frequencyHz, 12500);
        expect(state.magThresholdG, 0.045);
        final roundTrip = ScannerTelemetry.tryParse(jsonEncode(state.toJson()));
        expect(roundTrip, isNotNull);
        expect(roundTrip!.sequence, 19);
        expect(roundTrip.frequencyHz, 12500);
        expect(roundTrip.thresholdMv, 75);
        expect(roundTrip.scanActive, isTrue);
      },
    );

    test('parses and round-trips v8.3 sample ranges, ADS PGA, and target stability', () {
      final state = ScannerTelemetry.tryParse(
        '{"protocolVersion":1,"settingsVersion":3,"seq":20,"firmwareVersion":"v8.3.0","profileId":0,"frequency":10000,"targetHit":true,"targetLocked":false,"ads1256Available":true,"ads1256Pga":8,"rxEnvelopeMv":714.2,"rxExcessMv":34.5,"magDeltaG":0.00042,"magDeltaNT":42.0,"resistivityReference":2.44,"sampleRangeValid":true,"sampleRangeMatch":true,"sampleCount":3,"rxMinMv":29.0,"rxMaxMv":42.0,"magMinNT":20.0,"magMaxNT":65.0}',
      );
      expect(state, isNotNull);
      expect(state!.supportsV83Settings, isTrue);
      expect(state.targetHit, isTrue);
      expect(state.targetLocked, isFalse);
      expect(state.ads1256Pga, 8);
      expect(state.magDeltaNT, 42.0);
      expect(state.sampleCount, 3);
      expect(state.rxMinMv, 29.0);
      expect(state.rxMaxMv, 42.0);
      expect(state.sampleRangeMatch, isTrue);
      expect(state.resistivityReference, 2.44);

      final roundTrip = ScannerTelemetry.tryParse(jsonEncode(state.toJson()));
      expect(roundTrip, isNotNull);
      expect(roundTrip!.supportsV83Settings, isTrue);
      expect(roundTrip.targetHit, isTrue);
      expect(roundTrip.targetLocked, isFalse);
      expect(roundTrip.ads1256Pga, 8);
      expect(roundTrip.rxMinMv, 29.0);
      expect(roundTrip.magMaxNT, 65.0);
    });
  });

  group('survey data', () {
    test('round-trips colored, classified standard cell metadata', () {
      final point = SurveyPoint(
        cell: 9,
        value: 67,
        profile: 'Gold',
        sensor: 'RM3100-SPI',
        scanMode: 'STANDARD',
        category: 'NON-FERROUS',
        colorHex: '#FFD700',
        profileId: 0,
        labelSource: 'MANUAL_LABEL',
        targetHit: true,
        targetLocked: true,
        depthProfileId: 0,
        depthConfigurationKey: 'STANDARD|ADS1256|10000|10|1.000|PGA1',
        rxAdcSource: 'ADS1256',
        rxEnvelopeMv: 723.0,
        rxExcessMv: 48.0,
        txFrequencyHz: 10000,
        txDutyPct: 10,
        txEnabled: true,
        similarityPct: 84,
        magDeltaG: 0.02,
        magDeltaNT: 2000,
        magXG: 0.1,
        magYG: -0.2,
        magZG: 0.3,
        time: DateTime.utc(2026, 1, 1, 0, 1),
      );
      final decoded = SurveyPoint.fromJson(point.toJson());
      expect(decoded.scanMode, 'STANDARD');
      expect(decoded.profile, 'Gold');
      expect(decoded.colorHex, '#FFD700');
      expect(decoded.profileId, 0);
      expect(decoded.labelSource, 'MANUAL_LABEL');
      expect(decoded.rxAdcSource, 'ADS1256');
      expect(decoded.targetHit, isTrue);
      expect(decoded.targetLocked, isTrue);
      expect(decoded.depthProfileId, 0);
      expect(
        decoded.depthConfigurationKey,
        'STANDARD|ADS1256|10000|10|1.000|PGA1',
      );
      expect(decoded.similarityPct, 84);
      expect(decoded.rxExcessMv, 48.0);
      expect(decoded.magDeltaNT, 2000.0);
      expect(decoded.txFrequencyHz, 10000);
      expect(decoded.txDutyPct, 10);
      expect(decoded.txEnabled, isTrue);
    });

    test('persists geology sample labels as manual annotations', () {
      final point = SurveyPoint(
        cell: 3,
        value: 54,
        profile: 'Mineral rock sample · manual label',
        sensor: 'RM3100-SPI',
        scanMode: 'STANDARD',
        category: 'GEOLOGY ANNOTATION',
        colorHex: '#8D6E63',
        profileId: 16,
        labelSource: 'MANUAL_LABEL',
        time: DateTime.utc(2026, 1, 1, 0, 2),
      );
      final decoded = SurveyPoint.fromJson(point.toJson());

      expect(decoded.profileId, 16);
      expect(decoded.labelSource, 'MANUAL_LABEL');
      expect(decoded.category, 'GEOLOGY ANNOTATION');
      expect(decoded.profile, contains('manual label'));
    });

    test('exports quoted two-mode cell data and escapes embedded quotes', () {
      final session = SurveySession(
        id: 's1',
        name: 'Test "north"',
        startedAt: DateTime.utc(2026, 1, 1),
        scanMode: 'MANUAL_MAG',
        points: [
          SurveyPoint(
            cell: 9,
            value: 42,
            profile: 'MAG-ONLY',
            sensor: 'RM3100-SPI',
            scanMode: 'MANUAL_MAG',
            category: 'MAGNETOMETER ONLY',
            colorHex: '#2EC4B6',
            profileId: 1,
            labelSource: 'MANUAL_LABEL',
            rxAdcSource: 'N/A',
            magDeltaG: 0.02,
            magDeltaNT: 2000,
            txFrequencyHz: null,
            txDutyPct: null,
            txEnabled: false,
            magXG: 0.1,
            magYG: -0.2,
            magZG: 0.3,
            time: DateTime.utc(2026, 1, 1, 0, 1),
          ),
        ],
      );
      final csv = SurveyRepository().toCsv(session);
      expect(csv, contains('"Test ""north"""'));
      expect(csv, contains('"cell","response_pct","scan_mode"'));
      expect(csv, contains('"9","42","MANUAL_MAG","MAGNETOMETER ONLY"'));
      expect(csv, contains('"assigned_profile_id","profile_label_source"'));
      expect(csv, contains('"1","MANUAL_LABEL"'));
      expect(csv, contains('"#2EC4B6"'));
      expect(csv, contains('"RM3100-SPI"'));
      expect(csv, contains('"0.02","2000.0","0.1","-0.2","0.3"'));
      expect(csv, contains('"tx_enabled","tx_frequency_hz","tx_duty_pct"'));
      expect(csv, contains('"mag_delta_g","mag_delta_nt"'));
      expect(csv, contains('"2000"'));
    });

    test(
      'exports georeferenced KML with escaped metadata and 8x8 grid offsets',
      () {
        final session = SurveySession(
          id: 'kml-test',
          name: 'North & <west>',
          startedAt: DateTime.utc(2026, 1, 1),
          scanMode: 'STANDARD',
          points: [
            SurveyPoint(
              cell: 1,
              value: 55,
              profile: 'Gold & silver',
              sensor: 'RM3100-SPI',
              scanMode: 'STANDARD',
              category: 'NON-FERROUS',
              colorHex: '#FFD700',
              labelSource: 'MANUAL_LABEL',
              time: DateTime.utc(2026, 1, 1, 0, 1),
            ),
            SurveyPoint(
              cell: 2,
              value: 70,
              profile: 'Copper',
              sensor: 'MMC5983MA',
              scanMode: 'STANDARD',
              category: 'NON-FERROUS',
              colorHex: '#E87A3E',
              time: DateTime.utc(2026, 1, 1, 0, 2),
            ),
          ],
        );
        final kml = SurveyRepository().toKml(
          session,
          originLatitude: 0,
          originLongitude: 0,
          gridSpacingMeters: 1,
          gridBearingDegrees: 90,
        );
        expect(kml, contains('North &amp; &lt;west&gt;'));
        expect(kml, contains('Gold &amp; silver'));
        expect(kml, contains('<Data name="cell"><value>1</value></Data>'));
        expect(
          kml,
          contains('<coordinates>0.00000000,0.00000000,0</coordinates>'),
        );
        expect(
          kml,
          contains('<coordinates>0.00000899,0.00000000,0</coordinates>'),
        );
        expect(kml, contains('<color>ff00d7ff</color>'));
        expect(kml, contains('</Document></kml>'));
      },
    );

    test('rejects invalid KML origin coordinates', () {
      expect(
        () => SurveyRepository().toKml(
          SurveySession(
            id: 'bad',
            name: 'Bad',
            startedAt: DateTime.utc(2026),
            points: [],
          ),
          originLatitude: 91,
          originLongitude: 0,
        ),
        throwsRangeError,
      );
    });
  });
}
