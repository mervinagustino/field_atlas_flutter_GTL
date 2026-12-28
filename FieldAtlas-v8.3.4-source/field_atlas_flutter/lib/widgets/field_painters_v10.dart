// ignore_for_file: deprecated_member_use

import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Metal profile categories for grouping connected anomalies with matching readings.
enum FieldMetalProfile {
  none(0, 'None', Colors.transparent),
  ferrous(1, 'Ferrous (Iron/Steel)', Color(0xFFFF3B30)),
  nonFerrous(2, 'Non-Ferrous (Cu/Al)', Color(0xFF00E5FF)),
  mineralized(3, 'Mineralized Soil', Color(0xFFFFB300));

  final int id;
  final String label;
  final Color baseColor;

  const FieldMetalProfile(this.id, this.label, this.baseColor);

  static FieldMetalProfile fromLabel(String? raw) {
    final s = (raw ?? '').toLowerCase();
    if (s.contains('iron') || s.contains('steel') || s.contains('ferrous')) {
      return FieldMetalProfile.ferrous;
    }
    if (s.contains('copper') ||
        s.contains('alu') ||
        s.contains('gold') ||
        s.contains('silver') ||
        s.contains('non-ferrous') ||
        s.contains('nonferrous')) {
      return FieldMetalProfile.nonFerrous;
    }
    if (s.contains('mineral') || s.contains('moist') || s.contains('soil')) {
      return FieldMetalProfile.mineralized;
    }
    return FieldMetalProfile.none;
  }
}

class VolumeVoxel {
  final double value; // Normalized 0.0 .. 1.0
  final FieldMetalProfile profile;

  const VolumeVoxel({required this.value, required this.profile});
}

class AnomalyShapeCluster {
  final int id;
  final FieldMetalProfile profile;
  final List<List<int>> xyzCells;
  final double avgValue;
  final double centroidX;
  final double centroidY;
  final double centroidDepthM;
  final double maxDepthM;

  const AnomalyShapeCluster({
    required this.id,
    required this.profile,
    required this.xyzCells,
    required this.avgValue,
    required this.centroidX,
    required this.centroidY,
    required this.centroidDepthM,
    required this.maxDepthM,
  });

  int get voxelCount => xyzCells.length;
}

/// 10x10x10 volumetric grid with seamless bilinear (2D) & trilinear (3D) sampling.
class FieldAtlasVolume10 {
  static const int size = 10;
  final double layerSpacingM;
  final List<VolumeVoxel> voxels; // z * 100 + y * 10 + x

  FieldAtlasVolume10({required this.voxels, this.layerSpacingM = 0.25})
    : assert(
        voxels.length == size * size * size,
        'Volume must have 1000 voxels',
      );

  int _index(int x, int y, int z) => z * size * size + y * size + x;

  VolumeVoxel at(int x, int y, int z) {
    final cx = x.clamp(0, size - 1);
    final cy = y.clamp(0, size - 1);
    final cz = z.clamp(0, size - 1);
    return voxels[_index(cx, cy, cz)];
  }

  double sampleBilinearSlice(double gx, double gy, int z) {
    final cz = z.clamp(0, size - 1);
    final x0 = gx.floor().clamp(0, size - 1);
    final y0 = gy.floor().clamp(0, size - 1);
    final x1 = (x0 + 1).clamp(0, size - 1);
    final y1 = (y0 + 1).clamp(0, size - 1);

    final tx = (gx - x0).clamp(0.0, 1.0);
    final ty = (gy - y0).clamp(0.0, 1.0);

    final v00 = at(x0, y0, cz).value;
    final v10 = at(x1, y0, cz).value;
    final v01 = at(x0, y1, cz).value;
    final v11 = at(x1, y1, cz).value;

    final top = v00 + (v10 - v00) * tx;
    final bot = v01 + (v11 - v01) * tx;
    return (top + (bot - top) * ty).clamp(0.0, 1.0);
  }

  double sampleTrilinear(double gx, double gy, double gz) {
    final x0 = gx.floor().clamp(0, size - 1);
    final y0 = gy.floor().clamp(0, size - 1);
    final z0 = gz.floor().clamp(0, size - 1);
    final x1 = (x0 + 1).clamp(0, size - 1);
    final y1 = (y0 + 1).clamp(0, size - 1);
    final z1 = (z0 + 1).clamp(0, size - 1);

    final tx = (gx - x0).clamp(0.0, 1.0);
    final ty = (gy - y0).clamp(0.0, 1.0);
    final tz = (gz - z0).clamp(0.0, 1.0);

    double lerp(double a, double b, double t) => a + (b - a) * t;

    final c000 = at(x0, y0, z0).value;
    final c100 = at(x1, y0, z0).value;
    final c010 = at(x0, y1, z0).value;
    final c110 = at(x1, y1, z0).value;
    final c001 = at(x0, y0, z1).value;
    final c101 = at(x1, y0, z1).value;
    final c011 = at(x0, y1, z1).value;
    final c111 = at(x1, y1, z1).value;

    final c00 = lerp(c000, c100, tx);
    final c10 = lerp(c010, c110, tx);
    final c01 = lerp(c001, c101, tx);
    final c11 = lerp(c011, c111, tx);

    final c0 = lerp(c00, c10, ty);
    final c1 = lerp(c01, c11, ty);

    return lerp(c0, c1, tz).clamp(0.0, 1.0);
  }

  /// 6-neighbor 3D BFS clustering for connected anomalies sharing profile & reading tolerance.
  List<AnomalyShapeCluster> detectClusters({
    double threshold = 0.40,
    double readingTolerance = 0.30,
    FieldMetalProfile? profileFilter,
  }) {
    final visited = List<bool>.filled(size * size * size, false);
    final clusters = <AnomalyShapeCluster>[];
    var nextId = 1;

    const dirs = [
      [1, 0, 0],
      [-1, 0, 0],
      [0, 1, 0],
      [0, -1, 0],
      [0, 0, 1],
      [0, 0, -1],
    ];

    for (var z = 0; z < size; z++) {
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final startIdx = _index(x, y, z);
          if (visited[startIdx]) continue;

          final seed = at(x, y, z);
          if (seed.profile == FieldMetalProfile.none ||
              seed.value < threshold) {
            continue;
          }
          if (profileFilter != null && seed.profile != profileFilter) {
            continue;
          }

          final queue = Queue<List<int>>()..add([x, y, z]);
          visited[startIdx] = true;

          final cells = <List<int>>[];
          var sumVal = 0.0;
          var sumX = 0.0;
          var sumY = 0.0;
          var sumDepth = 0.0;
          var maxDepth = 0.0;

          while (queue.isNotEmpty) {
            final cur = queue.removeFirst();
            final cx = cur[0];
            final cy = cur[1];
            final cz = cur[2];
            final s = at(cx, cy, cz);

            cells.add(cur);
            final depthM = (cz + 0.5) * layerSpacingM;
            sumVal += s.value;
            sumX += cx.toDouble();
            sumY += cy.toDouble();
            sumDepth += depthM;
            if (depthM > maxDepth) maxDepth = depthM;

            for (final d in dirs) {
              final nx = cx + d[0];
              final ny = cy + d[1];
              final nz = cz + d[2];
              if (nx < 0 ||
                  nx >= size ||
                  ny < 0 ||
                  ny >= size ||
                  nz < 0 ||
                  nz >= size) {
                continue;
              }
              final nIdx = _index(nx, ny, nz);
              if (visited[nIdx]) continue;

              final ns = at(nx, ny, nz);
              if (ns.profile == seed.profile &&
                  ns.value >= threshold &&
                  (ns.value - seed.value).abs() <= readingTolerance) {
                visited[nIdx] = true;
                queue.add([nx, ny, nz]);
              }
            }
          }

          if (cells.length >= 2) {
            clusters.add(
              AnomalyShapeCluster(
                id: nextId++,
                profile: seed.profile,
                xyzCells: cells,
                avgValue: sumVal / cells.length,
                centroidX: sumX / cells.length,
                centroidY: sumY / cells.length,
                centroidDepthM: sumDepth / cells.length,
                maxDepthM: maxDepth,
              ),
            );
          }
        }
      }
    }

    clusters.sort((a, b) => b.voxelCount.compareTo(a.voxelCount));
    return clusters;
  }

  factory FieldAtlasVolume10.syntheticDemo({double layerSpacingM = 0.25}) {
    final voxels = <VolumeVoxel>[];
    for (var z = 0; z < size; z++) {
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final dFerrous = math.sqrt(
            math.pow(x - 3.0, 2) +
                math.pow(y - 3.5, 2) +
                math.pow(z - 4.0, 2) * 1.25,
          );
          final dNonFerrous = math.sqrt(
            math.pow(x - 7.0, 2) +
                math.pow(y - 6.2, 2) +
                math.pow(z - 6.5, 2) * 1.25,
          );

          final v1 = math.exp(-dFerrous * dFerrous / 3.4);
          final v2 = math.exp(-dNonFerrous * dNonFerrous / 3.0);
          final noise = 0.06 * math.sin(x * 0.7 + z * 0.4) * math.cos(y * 0.65);
          final val = (v1 + v2 + noise).clamp(0.0, 1.0);

          var profile = FieldMetalProfile.none;
          if (v1 > 0.36 && v1 >= v2) {
            profile = FieldMetalProfile.ferrous;
          } else if (v2 > 0.36) {
            profile = FieldMetalProfile.nonFerrous;
          } else if (val > 0.24) {
            profile = FieldMetalProfile.mineralized;
          }

          voxels.add(VolumeVoxel(value: val, profile: profile));
        }
      }
    }
    return FieldAtlasVolume10(voxels: voxels, layerSpacingM: layerSpacingM);
  }
}

Color fieldAtlasHeatmapColor(double t) {
  final v = t.clamp(0.0, 1.0);
  if (v < 0.25) {
    return Color.lerp(
      const Color(0xFF0A1124),
      const Color(0xFF19647E),
      v / 0.25,
    )!;
  }
  if (v < 0.55) {
    return Color.lerp(
      const Color(0xFF19647E),
      const Color(0xFF00E5FF),
      (v - 0.25) / 0.30,
    )!;
  }
  if (v < 0.80) {
    return Color.lerp(
      const Color(0xFF00E5FF),
      const Color(0xFFFFB703),
      (v - 0.55) / 0.25,
    )!;
  }
  return Color.lerp(
    const Color(0xFFFFB703),
    const Color(0xFFFF2A55),
    (v - 0.80) / 0.20,
  )!;
}

/// Gridless 10x10 2D heatmap painter using bilinear interpolation.
class FieldAtlas2DHeatmapPainter extends CustomPainter {
  final FieldAtlasVolume10 volume;
  final int zLayer;

  const FieldAtlas2DHeatmapPainter({
    required this.volume,
    required this.zLayer,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const res = 128;
    final paint = Paint()..isAntiAlias = false;
    final cw = size.width / res;
    final ch = size.height / res;

    for (var py = 0; py < res; py++) {
      final gy = (py / (res - 1)) * 9.0;
      for (var px = 0; px < res; px++) {
        final gx = (px / (res - 1)) * 9.0;
        final val = volume.sampleBilinearSlice(gx, gy, zLayer);
        paint.color = fieldAtlasHeatmapColor(val);
        canvas.drawRect(
          Rect.fromLTWH(px * cw, py * ch, cw + 0.65, ch + 0.65),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant FieldAtlas2DHeatmapPainter oldDelegate) =>
      oldDelegate.zLayer != zLayer || oldDelegate.volume != volume;
}

class _VolumetricPoint {
  final double sx;
  final double sy;
  final double depth;
  final double val;
  final FieldMetalProfile profile;
  final int z;

  const _VolumetricPoint({
    required this.sx,
    required this.sy,
    required this.depth,
    required this.val,
    required this.profile,
    required this.z,
  });
}

/// Gridless 10x10x10 3D volumetric custom painter with layer slider & anomaly depth tags.
class FieldAtlas3DVolumePainter extends CustomPainter {
  final FieldAtlasVolume10 volume;
  final List<AnomalyShapeCluster> clusters;
  final int activeLayer;
  final bool slabMode;
  final double yaw;
  final double pitch;
  final double threshold;

  const FieldAtlas3DVolumePainter({
    required this.volume,
    required this.clusters,
    required this.activeLayer,
    required this.slabMode,
    required this.yaw,
    required this.pitch,
    this.threshold = 0.36,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.52);
    final scale = math.min(size.width, size.height) * 0.056;

    final cosY = math.cos(yaw);
    final sinY = math.sin(yaw);
    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);

    (Offset, double) project(double x, double y, double z) {
      final cx = x - 4.5;
      final cy = y - 4.5;
      final cz = z - 4.5;

      final rx = cx * cosY - cz * sinY;
      final rz1 = cx * sinY + cz * cosY;

      final ry = cy * cosP - rz1 * sinP;
      final rz2 = cy * sinP + rz1 * cosP;

      final persp = 14.0 / (14.0 + rz2);
      return (
        Offset(center.dx + rx * scale * persp, center.dy + ry * scale * persp),
        rz2,
      );
    }

    // Outer reference frame only (no internal grid lines)
    final framePaint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final corners = [
      for (final z in [0.0, 9.0])
        for (final y in [0.0, 9.0])
          for (final x in [0.0, 9.0]) project(x, y, z).$1,
    ];
    void edge(int a, int b) =>
        canvas.drawLine(corners[a], corners[b], framePaint);
    for (final base in [0, 4]) {
      edge(base + 0, base + 1);
      edge(base + 1, base + 3);
      edge(base + 3, base + 2);
      edge(base + 2, base + 0);
    }
    for (var i = 0; i < 4; i++) {
      edge(i, i + 4);
    }

    final points = <_VolumetricPoint>[];
    for (var z = 0; z <= 9; z++) {
      final inSlab = (z - activeLayer).abs() <= 1;
      if (!slabMode && z != activeLayer) continue;
      if (slabMode && !inSlab) continue;

      for (var gy = 0.0; gy <= 9.0; gy += 0.5) {
        for (var gx = 0.0; gx <= 9.0; gx += 0.5) {
          final val = volume.sampleTrilinear(gx, gy, z.toDouble());
          if (val < threshold) continue;
          final sample = volume.at(gx.round(), gy.round(), z);
          final (pt, depth) = project(gx, gy, z.toDouble());
          points.add(
            _VolumetricPoint(
              sx: pt.dx,
              sy: pt.dy,
              depth: depth,
              val: val,
              profile: sample.profile,
              z: z,
            ),
          );
        }
      }
    }

    points.sort((a, b) => b.depth.compareTo(a.depth));

    for (final p in points) {
      final isActive = p.z == activeLayer;
      final alpha = isActive ? 0.56 : 0.14;
      final baseColor = p.profile == FieldMetalProfile.none
          ? fieldAtlasHeatmapColor(p.val)
          : Color.lerp(
              fieldAtlasHeatmapColor(p.val),
              p.profile.baseColor,
              0.58,
            )!;

      final radius = (p.val * scale * 0.72).clamp(2.0, scale * 0.85);
      final paint = Paint()
        ..color = baseColor.withValues(alpha: alpha)
        ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, radius * 0.55);

      canvas.drawCircle(Offset(p.sx, p.sy), radius, paint);
    }

    for (final cluster in clusters) {
      final zCoord = (cluster.centroidDepthM / volume.layerSpacingM - 0.5)
          .clamp(0.0, 9.0);
      final (pos, _) = project(cluster.centroidX, cluster.centroidY, zCoord);
      canvas.drawCircle(pos, 5.0, Paint()..color = cluster.profile.baseColor);

      final tp = TextPainter(
        text: TextSpan(
          text: '#${cluster.id} ${cluster.centroidDepthM.toStringAsFixed(2)}m',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.bold,
            backgroundColor: Colors.black54,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos + const Offset(7, -6));
    }
  }

  @override
  bool shouldRepaint(covariant FieldAtlas3DVolumePainter oldDelegate) =>
      oldDelegate.activeLayer != activeLayer ||
      oldDelegate.slabMode != slabMode ||
      oldDelegate.yaw != yaw ||
      oldDelegate.pitch != pitch ||
      oldDelegate.threshold != threshold ||
      oldDelegate.clusters != clusters;
}

/// Drop-in interactive widget combining 10x10x10 3D volume, 10x10 2D slice, and layer slider.
class FieldAtlasVolumeVisualizer extends StatefulWidget {
  final FieldAtlasVolume10? volume;

  const FieldAtlasVolumeVisualizer({super.key, this.volume});

  @override
  State<FieldAtlasVolumeVisualizer> createState() =>
      _FieldAtlasVolumeVisualizerState();
}

class _FieldAtlasVolumeVisualizerState
    extends State<FieldAtlasVolumeVisualizer> {
  late FieldAtlasVolume10 _volume;

  @override
  void initState() {
    super.initState();
    _volume = widget.volume ?? FieldAtlasVolume10.syntheticDemo();
  }

  @override
  void didUpdateWidget(covariant FieldAtlasVolumeVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.volume != widget.volume) {
      _volume = widget.volume ?? FieldAtlasVolume10.syntheticDemo();
    }
  }

  int _layer = 4;
  bool _slabMode = true;
  double _yaw = 0.65;
  double _pitch = 0.42;
  FieldMetalProfile? _filter;

  @override
  Widget build(BuildContext context) {
    final clusters = _volume.detectClusters(profileFilter: _filter);

    return Column(
      children: [
        Expanded(
          flex: 3,
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: GestureDetector(
                  onPanUpdate: (d) {
                    setState(() {
                      _yaw += d.delta.dx * 0.012;
                      _pitch = (_pitch + d.delta.dy * 0.012).clamp(-1.2, 1.2);
                    });
                  },
                  child: CustomPaint(
                    painter: FieldAtlas3DVolumePainter(
                      volume: _volume,
                      clusters: clusters,
                      activeLayer: _layer,
                      slabMode: _slabMode,
                      yaw: _yaw,
                      pitch: _pitch,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '2D Slice Z=$_layer (${((_layer + 0.5) * _volume.layerSpacingM).toStringAsFixed(2)}m)',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: CustomPaint(
                            painter: FieldAtlas2DHeatmapPainter(
                              volume: _volume,
                              zLayer: _layer,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            const SizedBox(width: 8),
            const Text('Layer Z:', style: TextStyle(color: Colors.white)),
            Expanded(
              child: Slider(
                min: 0,
                max: 9,
                divisions: 9,
                value: _layer.toDouble(),
                onChanged: (v) => setState(() => _layer = v.round()),
              ),
            ),
            FilterChip(
              label: const Text('Slab'),
              selected: _slabMode,
              onSelected: (v) => setState(() => _slabMode = v),
            ),
            const SizedBox(width: 8),
          ],
        ),
        Wrap(
          spacing: 6,
          children: [
            ChoiceChip(
              label: const Text('All'),
              selected: _filter == null,
              onSelected: (_) => setState(() => _filter = null),
            ),
            for (final p in [
              FieldMetalProfile.ferrous,
              FieldMetalProfile.nonFerrous,
            ])
              ChoiceChip(
                label: Text(p.label.split(' ').first),
                selected: _filter == p,
                onSelected: (_) => setState(() => _filter = p),
              ),
          ],
        ),
      ],
    );
  }
}
