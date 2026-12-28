// ignore_for_file: deprecated_member_use

import 'dart:math' as math;

import 'package:flutter/material.dart';

class SignalPainter extends CustomPainter {
  const SignalPainter(this.values, {required this.mode, required this.color});
  final List<double> values;
  final String mode;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(
        Offset(0, size.height * i / 4),
        Offset(size.width, size.height * i / 4),
        grid,
      );
    }
    if (mode == 'GAUGE') {
      _paintGauge(canvas, size);
      return;
    }
    if (values.isEmpty) return;
    if (mode == 'BAR') {
      final w = size.width / values.length;
      for (var i = 0; i < values.length; i++) {
        final h = values[i].clamp(0, 100).toDouble() / 100 * size.height;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              i * w + 1,
              size.height - h,
              math.max(1, w - 2).toDouble(),
              h,
            ),
            const Radius.circular(2),
          ),
          Paint()..color = color.withValues(alpha: .85),
        );
      }
      return;
    }
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final p = Offset(
        i * size.width / math.max(1, values.length - 1),
        size.height * (1 - values[i].clamp(0, 100).toDouble() / 100),
      );
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _paintGauge(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * .86);
    final radius = math.min(size.width * .38, size.height * .72).toDouble();
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final value = values.isEmpty ? 0.0 : values.last.clamp(0, 100).toDouble();
    final segments = <({int from, int to, Color color})>[
      (from: 0, to: 60, color: const Color(0xFF35C878)),
      (from: 60, to: 80, color: const Color(0xFFFFC247)),
      (from: 80, to: 100, color: const Color(0xFFFF5B61)),
    ];
    for (final segment in segments) {
      final start = math.pi + segment.from / 100 * math.pi;
      final sweep = (segment.to - segment.from) / 100 * math.pi;
      canvas.drawArc(
        bounds,
        start,
        sweep,
        false,
        Paint()
          ..color = segment.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round,
      );
    }
    for (var pct = 0; pct <= 100; pct += 20) {
      final angle = math.pi + pct / 100 * math.pi;
      final inner =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius - 12);
      final outer =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius + 1);
      canvas.drawLine(
        inner,
        outer,
        Paint()
          ..color = Colors.white70
          ..strokeWidth = 1.5,
      );
      final labelPoint =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius - 27);
      final painter = TextPainter(
        text: TextSpan(
          text: '$pct',
          style: const TextStyle(color: Colors.white70, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        labelPoint - Offset(painter.width / 2, painter.height / 2),
      );
    }
    final needleAngle = math.pi + value / 100 * math.pi;
    final needleEnd =
        center +
        Offset(math.cos(needleAngle), math.sin(needleAngle)) * (radius - 30);
    canvas.drawLine(
      center,
      needleEnd,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(center, 5, Paint()..color = Colors.white);
    final text = TextPainter(
      text: TextSpan(
        text: '${value.round()}%',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 24,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(
      canvas,
      Offset(center.dx - text.width / 2, center.dy - radius * .62),
    );
  }

  @override
  bool shouldRepaint(covariant SignalPainter old) =>
      old.values != values || old.mode != mode || old.color != color;
}

class SurveyPainter extends CustomPainter {
  const SurveyPainter(
    this.values,
    this.occupied,
    this.cellColors,
    this.selected, {
    this.surface = false,
    this.rotationX = .72,
    this.rotationY = -.62,
    this.zoom = 1,
    this.positiveHits = const [],
    this.layerFilter = 0,
    this.minimumResponse = 0,
    this.rxExcessMv = const [],
    this.magDeltaNT = const [],
    this.depthValuesMeters = const [],
    this.depthBandFilter = -1,
    this.profileLabels = const [],
    this.dataLayer = 0,
    this.palette = 0,
    this.showContours = false,
    this.highlightSharpPeaks = false,
    this.moistureLabelsOnly = false,
    this.livePreviewValue,
    this.livePreviewHit = false,
    this.livePreviewProfileColor,
  });

  final List<double> values;
  final List<bool> occupied;
  final List<Color?> cellColors;
  final int selected;
  final bool surface;
  final double rotationX, rotationY;
  final double zoom;
  final List<bool> positiveHits;
  final int layerFilter;
  final double minimumResponse;
  final List<double?> rxExcessMv, magDeltaNT;
  final List<double?> depthValuesMeters;
  // -1 shows all estimates; 0..9 selects one of ten equal bands over the
  // estimates present in this survey, not fixed one-metre slices.
  final int depthBandFilter;
  final List<String?> profileLabels;
  // 0 = response %, 1 = measured RX excess mV, 2 = magnetic ΔnT,
  // 3 = experimental calibrated depth in metres.
  final int dataLayer;
  // 0 = Atlas, 1 = Ironbow, 2 = JetMap, 3 = Viridis, 4 = Inferno, 5 = Cividis.
  final int palette;
  final bool showContours, highlightSharpPeaks, moistureLabelsOnly;
  final int? livePreviewValue;
  final bool livePreviewHit;
  final Color? livePreviewProfileColor;

  bool _isLivePreview(int index) =>
      index == selected && livePreviewValue != null;

  double? _metricValue(int index) {
    if (index < 0 || index >= 64) return null;
    final value = switch (dataLayer) {
      1 => index < rxExcessMv.length ? rxExcessMv[index] : null,
      2 => index < magDeltaNT.length ? magDeltaNT[index] : null,
      3 => index < depthValuesMeters.length ? depthValuesMeters[index] : null,
      _ => index < values.length ? values[index] : null,
    };
    return value != null && value.isFinite ? value : null;
  }

  double get _metricMagnitudeMax {
    var maximum = 0.0;
    for (var i = 0; i < 64; i++) {
      final value = _metricValue(i);
      if (value != null) maximum = math.max(maximum, value.abs()).toDouble();
    }
    return maximum;
  }

  (double, double)? get _depthRange {
    var minimum = double.infinity;
    var maximum = double.negativeInfinity;
    for (var i = 0; i < 64; i++) {
      if (i >= occupied.length ||
          !occupied[i] ||
          i >= depthValuesMeters.length) {
        continue;
      }
      final depth = depthValuesMeters[i];
      if (depth == null || !depth.isFinite || depth < 0) continue;
      minimum = math.min(minimum, depth).toDouble();
      maximum = math.max(maximum, depth).toDouble();
    }
    return minimum.isFinite && maximum.isFinite ? (minimum, maximum) : null;
  }

  static int depthBandIndex(double depth, double minimum, double maximum) {
    if (!depth.isFinite || !minimum.isFinite || !maximum.isFinite) return -1;
    if (maximum <= minimum) return 0;
    return (((depth - minimum) / (maximum - minimum) * 10).floor()).clamp(0, 9);
  }

  bool get interpolationReady =>
      layerFilter == 0 &&
      occupied.length >= 64 &&
      List<int>.generate(64, (i) => i).every(
        (i) =>
            occupied[i] &&
            _metricValue(i) != null &&
            (!moistureLabelsOnly || _isMoistureLabel(i)),
      );

  bool _isMoistureLabel(int index) =>
      index < profileLabels.length &&
      (profileLabels[index] ?? '').toLowerCase().contains('moist');

  Set<int> get sharpPeakCells {
    if (!interpolationReady) return const {};
    final maximum = _metricMagnitudeMax;
    if (maximum <= 0) return const {};
    final minimumProminence = maximum * .12;
    final peaks = <int>{};
    for (var y = 1; y < 7; y++) {
      for (var x = 1; x < 7; x++) {
        final index = y * 8 + x;
        final center = _metricValue(index)!.abs();
        var neighborMaximum = 0.0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            if (dx == 0 && dy == 0) continue;
            final neighbor = _metricValue((y + dy) * 8 + x + dx)!;
            neighborMaximum = math
                .max(neighborMaximum, neighbor.abs())
                .toDouble();
          }
        }
        if (center - neighborMaximum >= minimumProminence) peaks.add(index);
      }
    }
    return peaks;
  }

  List<(Offset, Offset)> _contourSegments(
    int x,
    int y,
    List<double> cornerValues,
    double level,
  ) {
    final points = [
      Offset(x.toDouble(), y.toDouble()),
      Offset((x + 1).toDouble(), y.toDouble()),
      Offset((x + 1).toDouble(), (y + 1).toDouble()),
      Offset(x.toDouble(), (y + 1).toDouble()),
    ];
    const edges = [(0, 1), (1, 2), (2, 3), (3, 0)];
    final crossings = <Offset>[];
    for (final edge in edges) {
      final aIndex = edge.$1, bIndex = edge.$2;
      final a = cornerValues[aIndex], b = cornerValues[bIndex];
      if ((a < level && b >= level) || (a >= level && b < level)) {
        final t = (level - a) / (b - a);
        crossings.add(points[aIndex] + (points[bIndex] - points[aIndex]) * t);
      }
    }
    final segments = <(Offset, Offset)>[];
    for (var i = 0; i + 1 < crossings.length; i += 2) {
      segments.add((crossings[i], crossings[i + 1]));
    }
    return segments;
  }

  static double bilinearValue(
    double topLeft,
    double topRight,
    double bottomLeft,
    double bottomRight,
    double u,
    double v,
  ) {
    final top = topLeft * (1 - u) + topRight * u;
    final bottom = bottomLeft * (1 - u) + bottomRight * u;
    return top * (1 - v) + bottom * v;
  }

  double _normalizedHeight(double value) {
    if (dataLayer == 0) return (value.clamp(0, 100) / 100).toDouble();
    if (dataLayer == 3) {
      final range = _depthRange;
      if (range == null) return .5;
      final span = range.$2 - range.$1;
      if (span <= 1e-9) return .5;
      // Shallower estimates sit higher; deeper estimates move down the lattice.
      return (1 - (value - range.$1) / span).clamp(0, 1).toDouble();
    }
    final maximum = _metricMagnitudeMax;
    if (maximum <= 0) return 0;
    return (value.abs() / maximum).clamp(0, 1).toDouble();
  }

  Color _metricColor(double value) {
    if (dataLayer == 3) {
      final range = _depthRange;
      if (range == null || range.$2 - range.$1 <= 1e-9) {
        return paletteColor(palette, 50);
      }
      return paletteColor(
        palette,
        ((value - range.$1) / (range.$2 - range.$1) * 100)
            .clamp(0, 100)
            .toDouble(),
      );
    }
    if (dataLayer == 2) {
      final maximum = _metricMagnitudeMax;
      final t = maximum <= 0
          ? .5
          : (((value / maximum).clamp(-1, 1) + 1) / 2).toDouble();
      const negative = Color(0xFF4D8DFF);
      const neutral = Color(0xFF174943);
      const positive = Color(0xFFFF655D);
      return t < .5
          ? Color.lerp(negative, neutral, t * 2)!
          : Color.lerp(neutral, positive, (t - .5) * 2)!;
    }
    if (dataLayer == 1) {
      final maximum = _metricMagnitudeMax;
      final relative = maximum <= 0 ? 0.0 : value / maximum * 100;
      return paletteColor(palette, relative);
    }
    return paletteColor(palette, value);
  }

  String _formatMetric(double value) => switch (dataLayer) {
    1 => value.toStringAsFixed(0),
    2 => value.toStringAsFixed(0),
    3 => '${value.toStringAsFixed(2)} m',
    _ => '${value.round()}%',
  };

  static Color paletteColor(int palette, double value) {
    final t = (value.clamp(0, 100) / 100).toDouble();
    final stops = switch (palette) {
      1 => const <(double, Color)>[
        (0, Color(0xFF09091B)),
        (.2, Color(0xFF30145B)),
        (.4, Color(0xFF8D1D52)),
        (.6, Color(0xFFD33D32)),
        (.8, Color(0xFFF58B24)),
        (1, Color(0xFFFFF3A1)),
      ],
      2 => const <(double, Color)>[
        (0, Color(0xFF00007F)),
        (.2, Color(0xFF0000FF)),
        (.4, Color(0xFF00FFFF)),
        (.6, Color(0xFFFFFF00)),
        (.8, Color(0xFFFF0000)),
        (1, Color(0xFF7F0000)),
      ],
      3 => const <(double, Color)>[
        (0, Color(0xFF440154)),
        (.25, Color(0xFF3B528B)),
        (.5, Color(0xFF21918C)),
        (.75, Color(0xFF5EC962)),
        (1, Color(0xFFFDE725)),
      ],
      4 => const <(double, Color)>[
        (0, Color(0xFF000004)),
        (.2, Color(0xFF420A68)),
        (.4, Color(0xFF932667)),
        (.6, Color(0xFFDD513A)),
        (.8, Color(0xFFFBA40A)),
        (1, Color(0xFFFCFFA4)),
      ],
      5 => const <(double, Color)>[
        (0, Color(0xFF00224E)),
        (.25, Color(0xFF414D6B)),
        (.5, Color(0xFF7D7C78)),
        (.75, Color(0xFFBCA98A)),
        (1, Color(0xFFFFE945)),
      ],
      _ => const <(double, Color)>[
        (0, Color(0xFF2856A6)),
        (.35, Color(0xFF16B8A6)),
        (.75, Color(0xFFFFC247)),
        (1, Color(0xFFE85152)),
      ],
    };
    for (var i = 1; i < stops.length; i++) {
      final right = stops[i];
      if (t <= right.$1) {
        final left = stops[i - 1];
        final fraction = (t - left.$1) / (right.$1 - left.$1);
        return Color.lerp(left.$2, right.$2, fraction)!;
      }
    }
    return stops.last.$2;
  }

  void _drawReferenceCube(
    Canvas canvas,
    Offset Function(double, double, double) project,
  ) {
    const minimum = -3.5;
    const maximum = 4.5;
    const zMaximum = 8.0;
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: .14)
      ..strokeWidth = .55;
    void line(Offset a, Offset b) => canvas.drawLine(a, b, gridPaint);

    for (var division = 0; division <= 10; division++) {
      final fraction = division / 10;
      final coordinate = minimum + (maximum - minimum) * fraction;
      final z = zMaximum * fraction;
      line(project(minimum, coordinate, 0), project(maximum, coordinate, 0));
      line(project(coordinate, minimum, 0), project(coordinate, maximum, 0));
      line(
        project(coordinate, minimum, 0),
        project(coordinate, minimum, zMaximum),
      );
      line(project(minimum, minimum, z), project(maximum, minimum, z));
      line(
        project(minimum, coordinate, 0),
        project(minimum, coordinate, zMaximum),
      );
      line(project(minimum, minimum, z), project(minimum, maximum, z));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (surface) {
      _paintSurface(canvas, size);
    } else {
      _paintHeatmap(canvas, size);
    }
  }

  Color _baseColor(int index) => cellColors[index] ?? const Color(0xFF42D6C3);

  bool _passesLayer(int index) {
    final hit = index < positiveHits.length && positiveHits[index];
    final response = values[index];
    final passesSelected = switch (layerFilter) {
      1 => hit,
      2 => response >= minimumResponse,
      3 => hit && response >= minimumResponse,
      4 =>
        index < depthValuesMeters.length &&
            depthValuesMeters[index] != null &&
            depthValuesMeters[index]!.isFinite,
      _ => true,
    };
    if (!passesSelected) return false;
    if (layerFilter == 4 && depthBandFilter >= 0) {
      final range = _depthRange;
      final depth = index < depthValuesMeters.length
          ? depthValuesMeters[index]
          : null;
      if (range == null || depth == null || !depth.isFinite) return false;
      return depthBandIndex(depth, range.$1, range.$2) == depthBandFilter;
    }
    return true;
  }

  bool includesCell(int index) =>
      index >= 0 &&
      index < occupied.length &&
      occupied[index] &&
      _metricValue(index) != null &&
      (!moistureLabelsOnly || _isMoistureLabel(index)) &&
      _passesLayer(index);

  /// Whether all four measured corners of a surface patch pass active filters.
  bool canInterpolateSurfacePatch(int x, int y) {
    if (x < 0 || x >= 7 || y < 0 || y >= 7) return false;
    final topLeft = y * 8 + x;
    return [topLeft, topLeft + 1, topLeft + 8, topLeft + 9].every(includesCell);
  }

  void _paintHeatmap(Canvas canvas, Size size) {
    final cellW = size.width / 8, cellH = size.height / 8;
    final smooth = interpolationReady;
    if (smooth) {
      const subdivisions = 4;
      for (var y = 0; y < 7; y++) {
        for (var x = 0; x < 7; x++) {
          final i00 = y * 8 + x;
          final v00 = _metricValue(i00)!;
          final v10 = _metricValue(i00 + 1)!;
          final v01 = _metricValue(i00 + 8)!;
          final v11 = _metricValue(i00 + 9)!;
          for (var sy = 0; sy < subdivisions; sy++) {
            for (var sx = 0; sx < subdivisions; sx++) {
              final u0 = sx / subdivisions;
              final u1 = (sx + 1) / subdivisions;
              final v0 = sy / subdivisions;
              final v1 = (sy + 1) / subdivisions;
              final value = bilinearValue(
                v00,
                v10,
                v01,
                v11,
                (u0 + u1) / 2,
                (v0 + v1) / 2,
              );
              canvas.drawRect(
                Rect.fromLTWH(
                  (x + u0) * cellW,
                  (y + v0) * cellH,
                  (u1 - u0) * cellW,
                  (v1 - v0) * cellH,
                ),
                Paint()..color = _metricColor(value).withValues(alpha: .94),
              );
            }
          }
        }
      }
    }
    if (showContours && interpolationReady) {
      for (var y = 0; y < 7; y++) {
        for (var x = 0; x < 7; x++) {
          final i = y * 8 + x;
          final cornerValues = [
            _normalizedHeight(_metricValue(i)!),
            _normalizedHeight(_metricValue(i + 1)!),
            _normalizedHeight(_metricValue(i + 9)!),
            _normalizedHeight(_metricValue(i + 8)!),
          ];
          for (final level in const [.2, .4, .6, .8]) {
            for (final segment in _contourSegments(x, y, cornerValues, level)) {
              canvas.drawLine(
                Offset(segment.$1.dx * cellW, segment.$1.dy * cellH),
                Offset(segment.$2.dx * cellW, segment.$2.dy * cellH),
                Paint()
                  ..color = Colors.white.withValues(alpha: .72)
                  ..strokeWidth = 1.15,
              );
            }
          }
        }
      }
    }
    for (var i = 0; i < 64; i++) {
      final rect = Rect.fromLTWH(
        (i % 8) * cellW + 2,
        (i ~/ 8) * cellH + 2,
        cellW - 4,
        cellH - 4,
      );
      final savedVisible = includesCell(i);
      final preview =
          dataLayer == 0 && !moistureLabelsOnly && _isLivePreview(i);
      final visible = savedVisible || preview;
      final rawValue = preview ? livePreviewValue!.toDouble() : _metricValue(i);
      final response = preview ? livePreviewValue!.toDouble() : values[i];
      if (!smooth) {
        final fill = visible && rawValue != null
            ? _metricColor(rawValue)
                  .withValues(alpha: .55 + .4 * _normalizedHeight(rawValue))
            : const Color(0xFF192827);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(6)),
          Paint()..color = fill,
        );
      }

      // Thin top bar is the assigned/profile-label color; it does not encode
      // response intensity. Red corner dot is the independent hit flag.
      final profile = preview
          ? livePreviewProfileColor
          : (occupied[i] ? _baseColor(i) : null);
      if (visible && profile != null) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(rect.left, rect.top, rect.width, 3),
            const Radius.circular(3),
          ),
          Paint()..color = profile,
        );
      }
      final hit = preview
          ? livePreviewHit
          : (i < positiveHits.length && positiveHits[i]);
      if (visible && hit) {
        canvas.drawCircle(
          Offset(rect.right - 6, rect.top + 7),
          3.3,
          Paint()..color = const Color(0xFFFF5C5C),
        );
        canvas.drawCircle(
          Offset(rect.right - 6, rect.top + 7),
          3.3,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = .8,
        );
      }
      final outline = Paint()
        ..color = preview
            ? const Color(0xFF42D6C3)
            : (i == selected
                  ? const Color(0xFFE39A62)
                  : (visible && hit ? const Color(0xFFFF7777) : Colors.white12))
        ..style = PaintingStyle.stroke
        ..strokeWidth = preview || i == selected ? 2.5 : 1;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        outline,
      );
      if (visible && highlightSharpPeaks && sharpPeakCells.contains(i)) {
        canvas.drawCircle(
          rect.center,
          7,
          Paint()
            ..color = const Color(0xFFFFF176)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        canvas.drawCircle(
          rect.center,
          2,
          Paint()..color = const Color(0xFFFFF176),
        );
      }
      if (visible && rawValue != null) {
        final text = TextPainter(
          text: TextSpan(
            text: preview ? '${response.round()}%' : _formatMetric(rawValue),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: cellW - 8);
        text.paint(
          canvas,
          Offset(
            rect.center.dx - text.width / 2,
            rect.center.dy - text.height / 2,
          ),
        );
        if (preview) {
          final tag = TextPainter(
            text: const TextSpan(
              text: 'LIVE',
              style: TextStyle(
                color: Color(0xFFB7FFF4),
                fontSize: 6,
                fontWeight: FontWeight.bold,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: cellW - 8);
          tag.paint(
            canvas,
            Offset(rect.left + 3, rect.bottom - tag.height - 2),
          );
        }
      }
    }
  }

  void _drawDepthScale(
    Canvas canvas,
    Offset Function(double, double, double) project,
  ) {
    final range = _depthRange;
    if (range == null) return;
    const minimum = -3.5;
    const zMaximum = 8.0;
    for (var division = 0; division <= 10; division++) {
      final fraction = division / 10;
      final depth = range.$2 - (range.$2 - range.$1) * fraction;
      final painter = TextPainter(
        text: TextSpan(
          text: '${depth.toStringAsFixed(2)} m',
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 7,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final anchor = project(minimum - .45, minimum - .15, zMaximum * fraction);
      painter.paint(
        canvas,
        Offset(anchor.dx - painter.width / 2, anchor.dy - painter.height / 2),
      );
    }
  }

  void _paintSurface(Canvas canvas, Size size) {
    final scale =
        math.min(size.width * .052, size.height * .05).toDouble() * zoom;
    final origin = Offset(size.width * .5, size.height * .56);
    final cosY = math.cos(rotationY), sinY = math.sin(rotationY);
    final cosX = math.cos(rotationX), sinX = math.sin(rotationX);

    Offset project(double x, double y, double z) {
      final rx = x * cosY + z * sinY;
      final rz = -x * sinY + z * cosY;
      final ry = y * cosX - rz * sinX;
      final rz2 = y * sinX + rz * cosX;
      return Offset(
        origin.dx + rx * scale,
        origin.dy + ry * scale - rz2 * scale * 1.5,
      );
    }

    _drawReferenceCube(canvas, project);
    if (dataLayer == 3) _drawDepthScale(canvas, project);

    bool usable(int i) => includesCell(i);
    double rawValue(int i) => _metricValue(i)!;
    double heightFor(double value) => _normalizedHeight(value);
    final interpolatedCells = <int>{};

    // Interpolate only inside complete 2x2 blocks whose four samples pass the
    // active filter. Missing or filtered-out samples are never synthesized.
    const subdivisions = 6;
    for (var sum = 12; sum >= 0; sum--) {
      for (var y = 6; y >= 0; y--) {
        final x = sum - y;
        if (x < 0 || x > 6) continue;
        final i00 = y * 8 + x;
        final i10 = i00 + 1;
        final i01 = i00 + 8;
        final i11 = i01 + 1;
        if (!canInterpolateSurfacePatch(x, y)) continue;
        interpolatedCells.addAll([i00, i10, i01, i11]);
        double valueAt(double u, double v) {
          return bilinearValue(
            rawValue(i00),
            rawValue(i10),
            rawValue(i01),
            rawValue(i11),
            u,
            v,
          );
        }

        for (var sy = 0; sy < subdivisions; sy++) {
          for (var sx = 0; sx < subdivisions; sx++) {
            final u0 = sx / subdivisions, u1 = (sx + 1) / subdivisions;
            final v0 = sy / subdivisions, v1 = (sy + 1) / subdivisions;
            final a = project(
              x + u0 - 3.5,
              y + v0 - 3.5,
              heightFor(valueAt(u0, v0)) * 8,
            );
            final b = project(
              x + u1 - 3.5,
              y + v0 - 3.5,
              heightFor(valueAt(u1, v0)) * 8,
            );
            final c = project(
              x + u1 - 3.5,
              y + v1 - 3.5,
              heightFor(valueAt(u1, v1)) * 8,
            );
            final d = project(
              x + u0 - 3.5,
              y + v1 - 3.5,
              heightFor(valueAt(u0, v1)) * 8,
            );
            final path = Path()
              ..moveTo(a.dx, a.dy)
              ..lineTo(b.dx, b.dy)
              ..lineTo(c.dx, c.dy)
              ..lineTo(d.dx, d.dy)
              ..close();
            canvas.drawPath(
              path,
              Paint()
                ..color = _metricColor(valueAt((u0 + u1) / 2, (v0 + v1) / 2))
                    .withValues(alpha: .98),
            );
          }
        }
      }
    }

    if (showContours && interpolationReady) {
      for (var y = 0; y < 7; y++) {
        for (var x = 0; x < 7; x++) {
          final i = y * 8 + x;
          final cornerValues = [
            _normalizedHeight(_metricValue(i)!),
            _normalizedHeight(_metricValue(i + 1)!),
            _normalizedHeight(_metricValue(i + 9)!),
            _normalizedHeight(_metricValue(i + 8)!),
          ];
          for (final level in const [.2, .4, .6, .8]) {
            for (final segment in _contourSegments(x, y, cornerValues, level)) {
              Offset projectContour(Offset point) {
                final z = level * 8 + .08;
                return project(point.dx - 3.5, point.dy - 3.5, z);
              }

              canvas.drawLine(
                projectContour(segment.$1),
                projectContour(segment.$2),
                Paint()
                  ..color = Colors.white.withValues(alpha: .82)
                  ..strokeWidth = 1.15,
              );
            }
          }
        }
      }
    }

    // Retain measured cells around the edges and incomplete patches.
    for (var sum = 14; sum >= 0; sum--) {
      for (var y = 7; y >= 0; y--) {
        final x = sum - y;
        if (x < 0 || x > 7) continue;
        final i = y * 8 + x;
        if (!usable(i) || interpolatedCells.contains(i)) continue;
        final value = rawValue(i);
        final t = heightFor(value);
        final z = t * 8;
        final a = project(x - 3.5, y - 3.5, z);
        final b = project(x + 1 - 3.5, y - 3.5, z);
        final c = project(x + 1 - 3.5, y + 1 - 3.5, z);
        final d = project(x - 3.5, y + 1 - 3.5, z);
        final path = Path()
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..lineTo(c.dx, c.dy)
          ..lineTo(d.dx, d.dy)
          ..close();
        canvas.drawPath(
          path,
          Paint()..color = _metricColor(value).withValues(alpha: .58 + .4 * t),
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = i == selected ? const Color(0xFFFFB36C) : Colors.white30
            ..style = PaintingStyle.stroke
            ..strokeWidth = i == selected ? 2 : .8,
        );
        final label = TextPainter(
          text: TextSpan(
            text: _formatMetric(value),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.bold,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final center = project(x - 3, y - 3, z + .015);
        label.paint(
          canvas,
          Offset(center.dx - label.width / 2, center.dy - label.height / 2),
        );
      }
    }
    for (var i = 0; i < 64; i++) {
      if (!usable(i)) continue;
      final x = i % 8, y = i ~/ 8;
      final value = rawValue(i);
      final t = heightFor(value);
      final center = project(x - 3, y - 3, t * 8 + .08);
      final hit = i < positiveHits.length && positiveHits[i];
      canvas.drawCircle(center, 4.2, Paint()..color = _metricColor(value));
      canvas.drawCircle(center, 2.1, Paint()..color = _baseColor(i));
      if (highlightSharpPeaks && sharpPeakCells.contains(i)) {
        canvas.drawCircle(
          center,
          9.5,
          Paint()
            ..color = const Color(0xFFFFF176)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      if (hit) {
        canvas.drawCircle(
          center,
          6.5,
          Paint()
            ..color = const Color(0xFFFF5C5C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
      if (i == selected) {
        canvas.drawCircle(
          center,
          8.5,
          Paint()
            ..color = const Color(0xFFFFB36C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
      final label = TextPainter(
        text: TextSpan(
          text: _formatMetric(value),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 8,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset(center.dx - label.width / 2, center.dy - label.height - 4),
      );
    }
    if (dataLayer == 0 && livePreviewValue != null && !moistureLabelsOnly) {
      final x = selected % 8, y = selected ~/ 8;
      final t = (livePreviewValue!.clamp(0, 100) / 100).toDouble();
      final z = t * 8;
      final a = project(x - 3.5, y - 3.5, z + .02);
      final b = project(x + 1 - 3.5, y - 3.5, z + .02);
      final c = project(x + 1 - 3.5, y + 1 - 3.5, z + .02);
      final d = project(x - 3.5, y + 1 - 3.5, z + .02);
      final previewPath = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..lineTo(d.dx, d.dy)
        ..close();
      canvas.drawPath(
        previewPath,
        Paint()
          ..color = paletteColor(
            palette,
            livePreviewValue!.toDouble(),
          ).withValues(alpha: .82),
      );
      canvas.drawPath(
        previewPath,
        Paint()
          ..color = const Color(0xFF42D6C3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      final previewCenter = project(x - 3, y - 3, z + .04);
      if (livePreviewProfileColor != null) {
        canvas.drawCircle(
          previewCenter,
          3,
          Paint()..color = livePreviewProfileColor!,
        );
      }
      if (livePreviewHit) {
        canvas.drawCircle(
          previewCenter,
          7,
          Paint()
            ..color = const Color(0xFFFF5C5C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
      final liveLabel = TextPainter(
        text: TextSpan(
          text: '$livePreviewValue% LIVE',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 9,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width * .45);
      liveLabel.paint(
        canvas,
        Offset(
          previewCenter.dx - liveLabel.width / 2,
          previewCenter.dy - liveLabel.height - 7,
        ),
      );
    }

    final text = TextPainter(
      text: TextSpan(
        text: dataLayer == 3
            ? (_depthRange == null
                  ? 'CALIBRATED DEPTH · NO MATCHING IN-RANGE LOCKED CELL ESTIMATES'
                  : 'EXPERIMENTAL DEPTH · ${_depthRange!.$1.toStringAsFixed(2)}–${_depthRange!.$2.toStringAsFixed(2)} m · 10 EQUAL DISPLAY BANDS, NOT 10 m')
            : interpolationReady
            ? '${_layerName()} · 64/64 · 10×10×10 DISPLAY GRID · RELATIVE RESPONSE, NOT DEPTH (m)'
            : '${_layerName()} · SURFACE FILLS ONLY COMPLETE VISIBLE PATCHES · Z IS NOT DEPTH (m)',
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 9,
          letterSpacing: .3,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width);
    text.paint(canvas, Offset(4, size.height - 16));
  }

  String _layerName() => switch (dataLayer) {
    1 => 'TX/RX · RX EXCESS mV',
    2 => 'MAGNETOMETER · ΔnT',
    3 => 'EMPIRICAL CALIBRATED DEPTH · m',
    _ => 'RESPONSE %',
  };

  @override
  bool shouldRepaint(covariant SurveyPainter old) =>
      old.values != values ||
      old.occupied != occupied ||
      old.cellColors != cellColors ||
      old.selected != selected ||
      old.surface != surface ||
      old.rotationX != rotationX ||
      old.rotationY != rotationY ||
      old.zoom != zoom ||
      old.positiveHits != positiveHits ||
      old.layerFilter != layerFilter ||
      old.minimumResponse != minimumResponse ||
      old.rxExcessMv != rxExcessMv ||
      old.magDeltaNT != magDeltaNT ||
      old.depthValuesMeters != depthValuesMeters ||
      old.depthBandFilter != depthBandFilter ||
      old.profileLabels != profileLabels ||
      old.dataLayer != dataLayer ||
      old.palette != palette ||
      old.showContours != showContours ||
      old.highlightSharpPeaks != highlightSharpPeaks ||
      old.moistureLabelsOnly != moistureLabelsOnly ||
      old.livePreviewValue != livePreviewValue ||
      old.livePreviewHit != livePreviewHit ||
      old.livePreviewProfileColor != livePreviewProfileColor;
}
