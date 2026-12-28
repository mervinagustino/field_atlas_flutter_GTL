import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:field_atlas_companion/widgets/field_painters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<double> values() => List<double>.filled(64, 0);
  List<bool> occupied() => List<bool>.filled(64, true);
  List<bool> hits() => List<bool>.filled(64, false);
  List<ui.Color?> colors() =>
      List<ui.Color?>.filled(64, const ui.Color(0xFF009688));

  test('all-cells layer includes captured cells only', () {
    final captured = occupied()..[0] = false;
    final painter = SurveyPainter(values(), captured, colors(), 0);

    expect(painter.includesCell(0), isFalse);
    expect(painter.includesCell(1), isTrue);
    expect(painter.includesCell(-1), isFalse);
    expect(painter.includesCell(64), isFalse);
  });

  test('firmware target-hit layer filters to flagged samples', () {
    final response = values()..[1] = 82;
    final positive = hits()..[0] = true;
    final painter = SurveyPainter(
      response,
      occupied(),
      colors(),
      0,
      positiveHits: positive,
      layerFilter: 1,
    );

    expect(painter.includesCell(0), isTrue);
    expect(painter.includesCell(1), isFalse);
  });

  test(
    '3D surface interpolates only complete patches that pass the filter',
    () {
      final positive = hits()
        ..[0] = true
        ..[1] = true
        ..[8] = true
        ..[9] = true;
      final painter = SurveyPainter(
        values(),
        occupied(),
        colors(),
        0,
        surface: true,
        positiveHits: positive,
        layerFilter: 1,
      );

      expect(painter.canInterpolateSurfacePatch(0, 0), isTrue);
      expect(painter.canInterpolateSurfacePatch(1, 0), isFalse);
      expect(painter.canInterpolateSurfacePatch(-1, 0), isFalse);

      final recorder = ui.PictureRecorder();
      expect(
        () => painter.paint(ui.Canvas(recorder), const ui.Size(400, 300)),
        returnsNormally,
      );
      recorder.endRecording();
    },
  );

  test('response threshold and combined target/threshold layers work', () {
    final response = values()
      ..[0] = 69
      ..[1] = 70
      ..[2] = 91;
    final positive = hits()..[2] = true;
    final thresholdLayer = SurveyPainter(
      response,
      occupied(),
      colors(),
      0,
      layerFilter: 2,
      minimumResponse: 70,
    );
    final combinedLayer = SurveyPainter(
      response,
      occupied(),
      colors(),
      0,
      positiveHits: positive,
      layerFilter: 3,
      minimumResponse: 70,
    );

    expect(thresholdLayer.includesCell(0), isFalse);
    expect(thresholdLayer.includesCell(1), isTrue);
    expect(thresholdLayer.includesCell(2), isTrue);
    expect(combinedLayer.includesCell(1), isFalse);
    expect(combinedLayer.includesCell(2), isTrue);
  });

  test(
    'live preview paints without becoming a saved or interpolated sample',
    () {
      final captured = List<bool>.filled(64, false);
      final painter = SurveyPainter(
        values(),
        captured,
        colors(),
        10,
        livePreviewValue: 76,
        livePreviewHit: true,
        livePreviewProfileColor: const ui.Color(0xFFFFC107),
      );
      expect(painter.includesCell(10), isFalse);
      final recorder = ui.PictureRecorder();
      expect(
        () => painter.paint(ui.Canvas(recorder), const ui.Size(400, 400)),
        returnsNormally,
      );
      recorder.endRecording();

      final surfacePreview = SurveyPainter(
        values(),
        captured,
        colors(),
        10,
        surface: true,
        livePreviewValue: 76,
        livePreviewHit: true,
        livePreviewProfileColor: const ui.Color(0xFFFFC107),
      );
      final surfaceRecorder = ui.PictureRecorder();
      expect(
        () => surfacePreview.paint(
          ui.Canvas(surfaceRecorder),
          const ui.Size(400, 300),
        ),
        returnsNormally,
      );
      surfaceRecorder.endRecording();
    },
  );

  test('interpolated response surface renders only from captured samples', () {
    final response = values()
      ..[0] = 20
      ..[1] = 45
      ..[8] = 70
      ..[9] = 95;
    final captured = occupied()..[10] = false;
    final painter = SurveyPainter(
      response,
      captured,
      colors(),
      0,
      surface: true,
    );
    final recorder = ui.PictureRecorder();

    expect(
      () => painter.paint(ui.Canvas(recorder), const ui.Size(400, 300)),
      returnsNormally,
    );
    recorder.endRecording();
  });

  test('sensor layer interpolation waits for all 64 measured cells', () {
    final captured = List<bool>.filled(64, true)..[63] = false;
    final rx = List<double?>.filled(64, 20);
    final painter = SurveyPainter(
      values(),
      captured,
      colors(),
      0,
      rxExcessMv: rx,
      dataLayer: 1,
    );

    expect(painter.interpolationReady, isFalse);
    captured[63] = true;
    final complete = SurveyPainter(
      values(),
      captured,
      colors(),
      0,
      rxExcessMv: rx,
      dataLayer: 1,
    );
    expect(complete.interpolationReady, isTrue);
    expect(SurveyPainter.bilinearValue(0, 10, 20, 30, .5, .5), 15);
  });

  test(
    'depth filter selects calibrated cells and one of ten relative bands',
    () {
      final depths = List<double?>.filled(64, null)
        ..[0] = .1
        ..[1] = .5
        ..[2] = 1.0;
      final anyDepth = SurveyPainter(
        values(),
        occupied(),
        colors(),
        0,
        depthValuesMeters: depths,
        layerFilter: 4,
      );
      expect(anyDepth.includesCell(0), isTrue);
      expect(anyDepth.includesCell(2), isTrue);
      expect(anyDepth.includesCell(3), isFalse);

      final shallowBand = SurveyPainter(
        values(),
        occupied(),
        colors(),
        0,
        depthValuesMeters: depths,
        layerFilter: 4,
        depthBandFilter: 0,
      );
      expect(shallowBand.includesCell(0), isTrue);
      expect(shallowBand.includesCell(1), isFalse);

      final deepestBand = SurveyPainter(
        values(),
        occupied(),
        colors(),
        0,
        depthValuesMeters: depths,
        layerFilter: 4,
        depthBandFilter: 9,
      );
      expect(deepestBand.includesCell(2), isTrue);
      expect(deepestBand.includesCell(0), isFalse);
    },
  );

  test('depth band mapping clamps endpoints and handles degenerate ranges', () {
    expect(SurveyPainter.depthBandIndex(0, 0, 10), 0);
    expect(SurveyPainter.depthBandIndex(1, 0, 10), 1);
    expect(SurveyPainter.depthBandIndex(10, 0, 10), 9);
    expect(SurveyPainter.depthBandIndex(3, 3, 3), 0);
    expect(SurveyPainter.depthBandIndex(double.nan, 0, 10), -1);
  });

  test(
    'calibrated depth layer paints 3D without treating its grid as metres',
    () {
      final depths = List<double?>.filled(64, null)
        ..[0] = .15
        ..[1] = .32
        ..[8] = .51
        ..[9] = .86;
      final painter = SurveyPainter(
        values(),
        occupied(),
        colors(),
        9,
        surface: true,
        dataLayer: 3,
        depthValuesMeters: depths,
      );
      final recorder = ui.PictureRecorder();
      expect(
        () => painter.paint(ui.Canvas(recorder), const ui.Size(400, 300)),
        returnsNormally,
      );
      recorder.endRecording();
    },
  );

  test(
    'manual moisture-label filter is annotation-only and gates interpolation',
    () {
      final labels = List<String?>.filled(64, null)..[0] = 'Soil moist';
      final filtered = SurveyPainter(
        values(),
        occupied(),
        colors(),
        0,
        profileLabels: labels,
        moistureLabelsOnly: true,
      );

      expect(filtered.includesCell(0), isTrue);
      expect(filtered.includesCell(1), isFalse);
      expect(filtered.interpolationReady, isFalse);

      labels.fillRange(0, 64, 'Soil moist');
      final completeManualAnnotation = SurveyPainter(
        values(),
        occupied(),
        colors(),
        0,
        profileLabels: labels,
        moistureLabelsOnly: true,
      );
      expect(completeManualAnnotation.interpolationReady, isTrue);
    },
  );

  test('contours and sharp-peak markers render in 2D and 3D', () {
    final response = List<double>.filled(64, 20)..[27] = 90;
    for (final surface in [false, true]) {
      final painter = SurveyPainter(
        response,
        occupied(),
        colors(),
        27,
        surface: surface,
        showContours: true,
        highlightSharpPeaks: true,
      );
      expect(painter.interpolationReady, isTrue);
      expect(painter.sharpPeakCells, contains(27));
      final recorder = ui.PictureRecorder();
      expect(
        () => painter.paint(ui.Canvas(recorder), const ui.Size(400, 300)),
        returnsNormally,
      );
      recorder.endRecording();
    }
  });

  test('magnetometer layer renders signed values in 2D and 3D', () {
    final magnetic = List<double?>.filled(64, 12)..[9] = -28;
    for (final surface in [false, true]) {
      final painter = SurveyPainter(
        values(),
        occupied(),
        colors(),
        0,
        surface: surface,
        magDeltaNT: magnetic,
        dataLayer: 2,
      );
      final recorder = ui.PictureRecorder();
      expect(
        () => painter.paint(ui.Canvas(recorder), const ui.Size(400, 300)),
        returnsNormally,
      );
      recorder.endRecording();
    }
  });

  test('sequential palette ramps are distinct and clamp their endpoints', () {
    for (var palette = 0; palette < 6; palette++) {
      final low = SurveyPainter.paletteColor(palette, 0);
      final high = SurveyPainter.paletteColor(palette, 100);
      expect(low, isNot(high), reason: 'palette $palette should have a ramp');
      expect(SurveyPainter.paletteColor(palette, -10), low);
      expect(SurveyPainter.paletteColor(palette, 110), high);
    }
    expect(
      SurveyPainter.paletteColor(2, 0),
      const ui.Color(0xFF00007F),
      reason: 'JetMap should start at deep blue',
    );
    expect(
      SurveyPainter.paletteColor(2, 100),
      const ui.Color(0xFF7F0000),
      reason: 'JetMap should end at dark red',
    );
  });

  test('3D reference surface paints from multiple 360-degree orientations', () {
    final response = List<double>.generate(64, (i) => i * 100 / 63);
    final orientations = <(double, double)>[
      (35, 0),
      (215, 0),
      (35, 270),
      (35, 90),
      (0, 180),
      (180, 180),
      (360, 360),
    ];

    for (final (pitch, yaw) in orientations) {
      final painter = SurveyPainter(
        response,
        occupied(),
        colors(),
        31,
        surface: true,
        rotationX: pitch * math.pi / 180,
        rotationY: yaw * math.pi / 180,
        zoom: 1.2,
        palette: 3,
      );
      final recorder = ui.PictureRecorder();
      expect(
        () => painter.paint(ui.Canvas(recorder), const ui.Size(400, 300)),
        returnsNormally,
        reason: 'painting failed at pitch=$pitch°, yaw=$yaw°',
      );
      recorder.endRecording();
    }
  });
}
