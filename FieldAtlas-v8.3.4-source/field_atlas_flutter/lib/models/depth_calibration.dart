import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A user-entered, known-depth reference reading for one target profile and
/// one fixed scanner configuration. This is empirical calibration data, not a
/// factory calibration or a physical depth measurement.
class DepthCalibrationSample {
  const DepthCalibrationSample({
    required this.profileId,
    required this.profileName,
    required this.scanMode,
    required this.configurationKey,
    required this.featureName,
    required this.featureValue,
    required this.depthMeters,
    required this.capturedAt,
  });

  final int profileId;
  final String profileName;
  final String scanMode;
  final String configurationKey;
  final String featureName;
  final double featureValue;
  final double depthMeters;
  final DateTime capturedAt;

  Map<String, Object?> toJson() => {
    'profileId': profileId,
    'profileName': profileName,
    'scanMode': scanMode,
    'configurationKey': configurationKey,
    'featureName': featureName,
    'featureValue': featureValue,
    'depthMeters': depthMeters,
    'capturedAt': capturedAt.toIso8601String(),
  };

  factory DepthCalibrationSample.fromJson(Map<String, dynamic> json) {
    return DepthCalibrationSample(
      profileId: (json['profileId'] as num).toInt(),
      profileName: '${json['profileName'] ?? 'Unknown profile'}',
      scanMode: '${json['scanMode'] ?? ''}',
      configurationKey: '${json['configurationKey'] ?? ''}',
      featureName: '${json['featureName'] ?? ''}',
      featureValue: (json['featureValue'] as num).toDouble(),
      depthMeters: (json['depthMeters'] as num).toDouble(),
      capturedAt:
          DateTime.tryParse('${json['capturedAt']}') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

class DepthEstimate {
  const DepthEstimate({
    required this.depthMeters,
    required this.referenceCount,
  });

  final double depthMeters;
  final int referenceCount;
}

class DepthCalibrationModel {
  const DepthCalibrationModel._();

  static List<DepthCalibrationSample> matchingSamples({
    required List<DepthCalibrationSample> samples,
    required int profileId,
    required String scanMode,
    required String configurationKey,
  }) {
    final matching =
        samples
            .where(
              (sample) =>
                  sample.profileId == profileId &&
                  sample.scanMode == scanMode &&
                  sample.configurationKey == configurationKey &&
                  sample.featureValue.isFinite &&
                  sample.depthMeters.isFinite &&
                  sample.depthMeters >= 0,
            )
            .toList()
          ..sort((a, b) => a.featureValue.compareTo(b.featureValue));
    return matching;
  }

  /// Interpolates between at least two distinct, monotonic reference points.
  /// Returns null for inconsistent curves and for values outside the calibrated
  /// feature range; extrapolation is deliberately not permitted.
  static DepthEstimate? estimate({
    required List<DepthCalibrationSample> samples,
    required int profileId,
    required String scanMode,
    required String configurationKey,
    required double featureValue,
  }) {
    if (!featureValue.isFinite) return null;
    final points = matchingSamples(
      samples: samples,
      profileId: profileId,
      scanMode: scanMode,
      configurationKey: configurationKey,
    );
    if (points.length < 2 ||
        featureValue < points.first.featureValue ||
        featureValue > points.last.featureValue) {
      return null;
    }

    var depthTrend = 0;
    for (var i = 1; i < points.length; i++) {
      final featureDelta = points[i].featureValue - points[i - 1].featureValue;
      if (featureDelta <= 0) return null;
      final depthDelta = points[i].depthMeters - points[i - 1].depthMeters;
      if (depthDelta.abs() < 1e-9) continue;
      final segmentTrend = depthDelta > 0 ? 1 : -1;
      if (depthTrend != 0 && segmentTrend != depthTrend) return null;
      depthTrend = segmentTrend;
    }
    if (depthTrend == 0) return null;

    for (var i = 1; i < points.length; i++) {
      final left = points[i - 1];
      final right = points[i];
      if (featureValue <= right.featureValue) {
        final fraction =
            (featureValue - left.featureValue) /
            (right.featureValue - left.featureValue);
        final depth =
            left.depthMeters +
            (right.depthMeters - left.depthMeters) * fraction;
        if (!depth.isFinite || depth < 0) return null;
        return DepthEstimate(depthMeters: depth, referenceCount: points.length);
      }
    }
    return DepthEstimate(
      depthMeters: points.last.depthMeters,
      referenceCount: points.length,
    );
  }
}

class DepthCalibrationRepository {
  static const _key = 'field_atlas_depth_calibration_v1';

  Future<List<DepthCalibrationSample>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map(
            (item) => DepthCalibrationSample.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .where(
            (sample) =>
                sample.profileId >= 0 &&
                sample.profileId < 11 &&
                sample.featureValue.isFinite &&
                sample.depthMeters.isFinite &&
                sample.depthMeters >= 0,
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<DepthCalibrationSample> samples) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(samples.map((sample) => sample.toJson()).toList()),
    );
  }
}
