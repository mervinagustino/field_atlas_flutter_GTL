import 'package:field_atlas_companion/models/depth_calibration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const profileId = 2;
  const mode = 'STANDARD';
  const configuration = 'STANDARD|ADS1256|10000|10|1.000|PGA1';
  final references = [
    DepthCalibrationSample(
      profileId: profileId,
      profileName: 'Brass / Bronze',
      scanMode: mode,
      configurationKey: configuration,
      featureName: '|RX excess mV|',
      featureValue: 10,
      depthMeters: 3,
      capturedAt: DateTime.utc(2026),
    ),
    DepthCalibrationSample(
      profileId: profileId,
      profileName: 'Brass / Bronze',
      scanMode: mode,
      configurationKey: configuration,
      featureName: '|RX excess mV|',
      featureValue: 20,
      depthMeters: 2,
      capturedAt: DateTime.utc(2026),
    ),
    DepthCalibrationSample(
      profileId: profileId,
      profileName: 'Brass / Bronze',
      scanMode: mode,
      configurationKey: configuration,
      featureName: '|RX excess mV|',
      featureValue: 40,
      depthMeters: 1,
      capturedAt: DateTime.utc(2026),
    ),
  ];

  test('interpolates only between matching profile and setup references', () {
    final estimate = DepthCalibrationModel.estimate(
      samples: references,
      profileId: profileId,
      scanMode: mode,
      configurationKey: configuration,
      featureValue: 30,
    );

    expect(estimate, isNotNull);
    expect(estimate!.depthMeters, 1.5);
    expect(estimate.referenceCount, 3);
  });

  test('reference JSON round-trips without changing its values', () {
    final original = references.first;
    final restored = DepthCalibrationSample.fromJson(original.toJson());

    expect(restored.profileId, original.profileId);
    expect(restored.profileName, original.profileName);
    expect(restored.scanMode, original.scanMode);
    expect(restored.configurationKey, original.configurationKey);
    expect(restored.featureName, original.featureName);
    expect(restored.featureValue, original.featureValue);
    expect(restored.depthMeters, original.depthMeters);
    expect(restored.capturedAt, original.capturedAt);
  });

  test('returns no estimate outside the calibrated range', () {
    expect(
      DepthCalibrationModel.estimate(
        samples: references,
        profileId: profileId,
        scanMode: mode,
        configurationKey: configuration,
        featureValue: 50,
      ),
      isNull,
    );
  });

  test('does not use another profile or scanner configuration', () {
    expect(
      DepthCalibrationModel.estimate(
        samples: references,
        profileId: profileId + 1,
        scanMode: mode,
        configurationKey: configuration,
        featureValue: 20,
      ),
      isNull,
    );
    expect(
      DepthCalibrationModel.estimate(
        samples: references,
        profileId: profileId,
        scanMode: mode,
        configurationKey: '$configuration|different-gain',
        featureValue: 20,
      ),
      isNull,
    );
  });

  test('rejects inconsistent non-monotonic calibration points', () {
    final inconsistent = [
      ...references,
      DepthCalibrationSample(
        profileId: profileId,
        profileName: 'Brass / Bronze',
        scanMode: mode,
        configurationKey: configuration,
        featureName: '|RX excess mV|',
        featureValue: 60,
        depthMeters: 2.5,
        capturedAt: DateTime.utc(2026),
      ),
    ];
    expect(
      DepthCalibrationModel.estimate(
        samples: inconsistent,
        profileId: profileId,
        scanMode: mode,
        configurationKey: configuration,
        featureValue: 30,
      ),
      isNull,
    );
  });
}
