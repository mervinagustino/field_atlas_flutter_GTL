import 'package:field_atlas_companion/widgets/field_painters_v10.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('FieldAtlasVolume10 synthetic demo detects clusters and depth', () {
    final volume = FieldAtlasVolume10.syntheticDemo(layerSpacingM: 0.25);
    expect(volume.voxels.length, 1000);

    final clusters = volume.detectClusters(threshold: 0.40);
    expect(clusters.isNotEmpty, isTrue);

    for (final c in clusters) {
      expect(c.centroidDepthM, greaterThan(0));
      expect(c.maxDepthM, greaterThanOrEqualTo(c.centroidDepthM));
      expect(c.voxelCount, greaterThanOrEqualTo(2));
    }
  });

  test('Bilinear and trilinear sampling stay within [0, 1]', () {
    final volume = FieldAtlasVolume10.syntheticDemo();
    final sliceVal = volume.sampleBilinearSlice(4.3, 5.7, 4);
    final volVal = volume.sampleTrilinear(4.3, 5.7, 4.2);

    expect(sliceVal, inInclusiveRange(0.0, 1.0));
    expect(volVal, inInclusiveRange(0.0, 1.0));
  });
}
