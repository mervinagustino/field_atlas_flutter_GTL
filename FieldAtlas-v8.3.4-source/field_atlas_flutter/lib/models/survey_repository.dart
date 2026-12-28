import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

class SurveyPoint {
  const SurveyPoint({
    required this.cell,
    required this.value,
    required this.profile,
    required this.sensor,
    required this.time,
    this.scanMode = 'UNKNOWN',
    this.category = '',
    this.colorHex = '',
    this.rxAdcSource = 'UNKNOWN',
    this.profileId,
    this.labelSource = 'AUTO',
    this.targetHit = false,
    this.targetLocked = false,
    this.depthProfileId,
    this.depthConfigurationKey,
    this.rxEnvelopeMv,
    this.rxExcessMv,
    this.txFrequencyHz,
    this.txDutyPct,
    this.txEnabled,
    this.similarityPct,
    this.magDeltaG,
    this.magDeltaNT,
    this.magXG,
    this.magYG,
    this.magZG,
  });

  final int cell, value;
  final int? profileId;
  final int? depthProfileId;
  final int? txFrequencyHz, txDutyPct;
  final String profile, sensor, scanMode, category, colorHex, rxAdcSource;
  final String? depthConfigurationKey;
  final String labelSource;
  final DateTime time;
  final bool targetHit, targetLocked;
  final bool? txEnabled;
  final int? similarityPct;
  final double? rxEnvelopeMv,
      rxExcessMv,
      magDeltaG,
      magDeltaNT,
      magXG,
      magYG,
      magZG;

  Map<String, Object?> toJson() => {
    'cell': cell,
    'value': value,
    'profile': profile,
    'sensor': sensor,
    'scanMode': scanMode,
    'category': category,
    'colorHex': colorHex,
    'rxAdcSource': rxAdcSource,
    'profileId': profileId,
    'labelSource': labelSource,
    'targetHit': targetHit,
    'targetLocked': targetLocked,
    'depthProfileId': depthProfileId,
    'depthConfigurationKey': depthConfigurationKey,
    'rxEnvelopeMv': rxEnvelopeMv,
    'rxExcessMv': rxExcessMv,
    'txFrequencyHz': txFrequencyHz,
    'txDutyPct': txDutyPct,
    'txEnabled': txEnabled,
    'similarityPct': similarityPct,
    'magDeltaG': magDeltaG,
    'magDeltaNT': magDeltaNT,
    'magXG': magXG,
    'magYG': magYG,
    'magZG': magZG,
    'time': time.toIso8601String(),
  };

  factory SurveyPoint.fromJson(Map<String, dynamic> j) => SurveyPoint(
    cell: (j['cell'] as num).toInt(),
    value: (j['value'] as num).toInt(),
    profile: '${j['profile']}',
    sensor: '${j['sensor']}',
    scanMode: '${j['scanMode'] ?? 'UNKNOWN'}',
    category: '${j['category'] ?? ''}',
    colorHex: '${j['colorHex'] ?? ''}',
    rxAdcSource: '${j['rxAdcSource'] ?? 'UNKNOWN'}',
    profileId: _optionalInt(j['profileId']),
    labelSource: '${j['labelSource'] ?? 'AUTO'}',
    targetHit: j['targetHit'] == true,
    targetLocked: j['targetLocked'] == true,
    depthProfileId: _optionalInt(j['depthProfileId']),
    depthConfigurationKey: j['depthConfigurationKey'] is String
        ? j['depthConfigurationKey'] as String
        : null,
    rxEnvelopeMv: _optionalDouble(j['rxEnvelopeMv']),
    rxExcessMv: _optionalDouble(j['rxExcessMv']),
    txFrequencyHz: _optionalInt(j['txFrequencyHz']),
    txDutyPct: _optionalInt(j['txDutyPct']),
    txEnabled: j['txEnabled'] is bool ? j['txEnabled'] as bool : null,
    similarityPct: _optionalInt(j['similarityPct']),
    magDeltaG: _optionalDouble(j['magDeltaG']),
    magDeltaNT: _optionalDouble(j['magDeltaNT']),
    magXG: _optionalDouble(j['magXG']),
    magYG: _optionalDouble(j['magYG']),
    magZG: _optionalDouble(j['magZG']),
    time:
        DateTime.tryParse('${j['time']}') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}

class SurveySession {
  SurveySession({
    required this.id,
    required this.name,
    required this.startedAt,
    this.scanMode = 'UNKNOWN',
    this.points = const [],
  });

  final String id, name, scanMode;
  final DateTime startedAt;
  final List<SurveyPoint> points;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'startedAt': startedAt.toIso8601String(),
    'scanMode': scanMode,
    'points': points.map((p) => p.toJson()).toList(),
  };

  factory SurveySession.fromJson(Map<String, dynamic> j) => SurveySession(
    id: '${j['id']}',
    name: '${j['name']}',
    startedAt:
        DateTime.tryParse('${j['startedAt']}') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    scanMode: '${j['scanMode'] ?? 'UNKNOWN'}',
    points: (j['points'] as List? ?? [])
        .map((p) => SurveyPoint.fromJson(Map<String, dynamic>.from(p as Map)))
        .toList(),
  );
}

class SurveyRepository {
  static const _key = 'field_atlas_survey_sessions_v1';

  Future<List<SurveySession>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map(
            (x) => SurveySession.fromJson(Map<String, dynamic>.from(x as Map)),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<SurveySession> sessions) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(sessions.map((s) => s.toJson()).toList()),
    );
  }

  String toCsv(SurveySession session) {
    final rows = <List<Object?>>[
      ['session', session.name],
      ['session_scan_mode', session.scanMode],
      ['started_at', session.startedAt.toIso8601String()],
      [
        'cell',
        'response_pct',
        'scan_mode',
        'category',
        'profile_or_result',
        'assigned_profile_id',
        'profile_label_source',
        'profile_color_hex',
        'target_hit',
        'rx_adc_source',
        'rx_envelope_mv',
        'rx_excess_mv',
        'tx_enabled',
        'tx_frequency_hz',
        'tx_duty_pct',
        'classifier_similarity_pct',
        'mag_sensor',
        'mag_delta_g',
        'mag_delta_nt',
        'mag_x_g',
        'mag_y_g',
        'mag_z_g',
        'sampled_at',
      ],
      ...session.points.map(
        (p) => [
          p.cell,
          p.value,
          p.scanMode,
          p.category,
          p.profile,
          p.profileId,
          p.labelSource,
          p.colorHex,
          p.targetHit,
          p.rxAdcSource,
          p.rxEnvelopeMv,
          p.rxExcessMv,
          p.txEnabled,
          p.txFrequencyHz,
          p.txDutyPct,
          p.similarityPct,
          p.scanMode == 'MANUAL_MAG' ? p.sensor : '',
          p.magDeltaG,
          p.magDeltaNT,
          p.magXG,
          p.magYG,
          p.magZG,
          p.time.toIso8601String(),
        ],
      ),
    ];

    String esc(Object? value) {
      if (value == null) return '""';
      final s = '$value';
      return '"${s.replaceAll('"', '""')}"';
    }

    return rows.map((r) => r.map(esc).join(',')).join('\r\n');
  }

  /// Exports measured cells as KML points. The origin is the centre of cell 1;
  /// cell columns follow [gridBearingDegrees], and rows follow bearing + 90°.
  String toKml(
    SurveySession session, {
    required double originLatitude,
    required double originLongitude,
    double gridSpacingMeters = 1,
    double gridBearingDegrees = 90,
  }) {
    if (!originLatitude.isFinite ||
        originLatitude < -90 ||
        originLatitude > 90) {
      throw RangeError.range(originLatitude, -90, 90, 'originLatitude');
    }
    if (!originLongitude.isFinite ||
        originLongitude < -180 ||
        originLongitude > 180) {
      throw RangeError.range(originLongitude, -180, 180, 'originLongitude');
    }
    if (!gridSpacingMeters.isFinite ||
        gridSpacingMeters <= 0 ||
        gridSpacingMeters > 10000) {
      throw RangeError.range(gridSpacingMeters, 0, 10000, 'gridSpacingMeters');
    }
    if (!gridBearingDegrees.isFinite ||
        gridBearingDegrees < 0 ||
        gridBearingDegrees >= 360) {
      throw RangeError.range(gridBearingDegrees, 0, 360, 'gridBearingDegrees');
    }

    final out = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<kml xmlns="http://www.opengis.net/kml/2.2"><Document>')
      ..writeln('<name>${_xml(session.name)}</name>')
      ..writeln(
        '<description>Field Atlas survey ${_xml(session.scanMode)}. Coordinates are grid offsets from the centre of cell 1; measurements are relative sensor responses, not depth or material identification.</description>',
      );

    final styles = <String>{};
    for (final point in session.points) {
      final color = _kmlColor(point.colorHex);
      if (styles.add(color)) {
        out.writeln(
          '<Style id="s$color"><IconStyle><color>ff$color</color><scale>0.8</scale></IconStyle><LabelStyle><color>ff$color</color></LabelStyle></Style>',
        );
      }
    }

    for (final point in session.points) {
      if (point.cell < 1 || point.cell > 64) continue;
      final zeroBased = point.cell - 1;
      final row = zeroBased ~/ 8;
      final column = zeroBased % 8;
      final east = _offsetCoordinate(
        originLatitude,
        originLongitude,
        column * gridSpacingMeters,
        gridBearingDegrees,
      );
      final coordinate = _offsetCoordinate(
        east.$1,
        east.$2,
        row * gridSpacingMeters,
        gridBearingDegrees + 90,
      );
      final color = _kmlColor(point.colorHex);
      final safeName = 'Cell ${point.cell} · ${point.value}%';
      out
        ..writeln(
          '<Placemark><name>${_xml(safeName)}</name><styleUrl>#s$color</styleUrl>',
        )
        ..writeln('<ExtendedData>')
        ..writeln(_kmlData('session', session.name))
        ..writeln(_kmlData('cell', point.cell))
        ..writeln(_kmlData('response_pct', point.value))
        ..writeln(_kmlData('scan_mode', point.scanMode))
        ..writeln(_kmlData('category', point.category))
        ..writeln(_kmlData('profile', point.profile))
        ..writeln(_kmlData('profile_id', point.profileId))
        ..writeln(_kmlData('label_source', point.labelSource))
        ..writeln(_kmlData('sensor', point.sensor))
        ..writeln(_kmlData('target_hit', point.targetHit))
        ..writeln(_kmlData('rx_excess_mv', point.rxExcessMv))
        ..writeln(_kmlData('tx_enabled', point.txEnabled))
        ..writeln(_kmlData('tx_frequency_hz', point.txFrequencyHz))
        ..writeln(_kmlData('tx_duty_pct', point.txDutyPct))
        ..writeln(_kmlData('mag_delta_g', point.magDeltaG))
        ..writeln(_kmlData('mag_delta_nt', point.magDeltaNT))
        ..writeln(_kmlData('sampled_at', point.time.toIso8601String()))
        ..writeln(
          '</ExtendedData><Point><coordinates>${coordinate.$2.toStringAsFixed(8)},${coordinate.$1.toStringAsFixed(8)},0</coordinates></Point></Placemark>',
        );
    }
    out.writeln('</Document></kml>');
    return out.toString();
  }
}

String _kmlData(String name, Object? value) =>
    '<Data name="${_xml(name)}"><value>${_xml(value ?? '')}</value></Data>';

String _xml(Object value) => '$value'
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _kmlColor(String? hex) {
  final parsed =
      int.tryParse((hex ?? '').replaceFirst('#', ''), radix: 16) ?? 0x42D6C3;
  final rgb = parsed & 0xFFFFFF;
  final red = (rgb >> 16) & 0xFF;
  final green = (rgb >> 8) & 0xFF;
  final blue = rgb & 0xFF;
  return '${blue.toRadixString(16).padLeft(2, '0')}${green.toRadixString(16).padLeft(2, '0')}${red.toRadixString(16).padLeft(2, '0')}';
}

(double, double) _offsetCoordinate(
  double latitude,
  double longitude,
  double distanceMeters,
  double bearingDegrees,
) {
  if (distanceMeters == 0) return (latitude, longitude);
  const earthRadiusMeters = 6371008.8;
  final angularDistance = distanceMeters / earthRadiusMeters;
  final bearing = bearingDegrees * math.pi / 180;
  final lat1 = latitude * math.pi / 180;
  final lon1 = longitude * math.pi / 180;
  final lat2 = math.asin(
    math.sin(lat1) * math.cos(angularDistance) +
        math.cos(lat1) * math.sin(angularDistance) * math.cos(bearing),
  );
  final lon2 =
      lon1 +
      math.atan2(
        math.sin(bearing) * math.sin(angularDistance) * math.cos(lat1),
        math.cos(angularDistance) - math.sin(lat1) * math.sin(lat2),
      );
  final normalizedLon = (lon2 + 3 * math.pi) % (2 * math.pi) - math.pi;
  return (lat2 * 180 / math.pi, normalizedLon * 180 / math.pi);
}

int? _optionalInt(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value');

double? _optionalDouble(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value');
