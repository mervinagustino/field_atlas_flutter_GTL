import 'dart:async';

import 'package:bluetooth_serial_android/bluetooth_serial_android.dart';

import '../models/telemetry.dart';

const sppUuid = '00001101-0000-1000-8000-00805F9B34FB';

class SppClient {
  final _telemetry = StreamController<ScannerTelemetry>.broadcast();
  bool _connected = false;
  bool _reading = false;
  bool _disposed = false;
  String? _deviceAddress;
  Completer<void>? _pendingAck;
  String? _pendingCommand;
  Future<void> _commandQueue = Future<void>.value();

  Stream<ScannerTelemetry> get telemetry => _telemetry.stream;
  bool get isConnected => _connected;
  String? get deviceAddress => _deviceAddress;

  Future<List<Map<String, String>>> pairedDevices() async {
    final allowed = await FlutterBluetoothSerial.ensurePermissions();
    if (!allowed) {
      throw StateError(
        'Bluetooth permission denied. Allow Nearby devices/Bluetooth access in Android settings, then retry.',
      );
    }
    return FlutterBluetoothSerial.getPairedDevices();
  }

  Future<bool> connect(String address) async {
    if (_connected) await disconnect();
    final allowed = await FlutterBluetoothSerial.ensurePermissions();
    if (!allowed) {
      throw StateError(
        'Bluetooth permission denied. Allow Nearby devices/Bluetooth access in Android settings, then retry.',
      );
    }
    final ok = await FlutterBluetoothSerial.connect(
      address,
      uuid: sppUuid,
      timeoutMs: 12000,
    );
    _connected = ok;
    _deviceAddress = ok ? address : null;
    if (ok) unawaited(_readLoop());
    return ok;
  }

  Future<void> _readLoop() async {
    if (_reading) return;
    _reading = true;
    var lastValidTelemetry = DateTime.now();
    try {
      while (_connected && !_disposed) {
        final line = await FlutterBluetoothSerial.readLine('\n');
        if (!_connected || _disposed) break;
        if (line == null || line.trim().isEmpty) {
          if (DateTime.now().difference(lastValidTelemetry) >
              const Duration(seconds: 3)) {
            throw StateError(
              'No valid firmware telemetry received over SPP for 3 seconds. Check that FieldAtlas-v8 firmware is running and sending JSON lines.',
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 30));
          continue;
        }
        final text = line.trim();
        if (text == 'OK') {
          final pending = _pendingAck;
          if (pending != null && !pending.isCompleted) pending.complete();
          continue;
        }
        if (text == 'ERR') {
          final pending = _pendingAck;
          if (pending != null && !pending.isCompleted) {
            pending.completeError(
              StateError(
                'ESP32 rejected command ${_pendingCommand ?? ''}. Check scanner mode, TX, and calibration readiness.',
              ),
            );
          }
          continue;
        }
        final state = ScannerTelemetry.tryParse(text);
        if (state != null) {
          lastValidTelemetry = DateTime.now();
          if (!_telemetry.isClosed) _telemetry.add(state);
        } else if (DateTime.now().difference(lastValidTelemetry) >
            const Duration(seconds: 3)) {
          throw StateError(
            'No valid firmware telemetry received over SPP for 3 seconds. Check that FieldAtlas-v8 firmware is running and sending JSON lines.',
          );
        }
      }
    } catch (error, stack) {
      if (!_telemetry.isClosed) _telemetry.addError(error, stack);
      _connected = false;
      _deviceAddress = null;
    } finally {
      _reading = false;
    }
  }

  Future<void> ping() => _write('PING', waitForAck: false);

  Future<void> setScanMode(String mode) {
    final wireMode = switch (mode) {
      'STANDARD' => 'STANDARD',
      'MANUAL_MAG' => 'MANUAL',
      _ => throw ArgumentError.value(mode, 'mode', 'unsupported scan mode'),
    };
    return _write('SET_SCAN_MODE=$wireMode');
  }

  Future<void> setDisplayView(String view) {
    if (!const {'WAVE', 'BAR', 'GAUGE'}.contains(view)) {
      throw ArgumentError.value(view, 'view', 'unsupported display view');
    }
    return _write('SET_VIEW=$view');
  }

  Future<void> startManualScan() => _write('SCAN_START');
  Future<void> stopManualScan() => _write('SCAN_STOP');
  Future<void> startSurveyScan() => _write('SCAN_START');
  Future<void> stopSurveyScan() => _write('SCAN_STOP');
  Future<void> armSurveyMark() => _write('SURVEY_ARM');
  Future<void> disarmSurveyMark() => _write('SURVEY_DISARM');

  Future<void> setTransmitter(bool enabled) {
    final value = enabled ? 'ON' : 'OFF';
    return _write('SET_TX=$value');
  }

  Future<void> setTxDuty(int percent) {
    if (percent < 1 || percent > 25) {
      throw RangeError.range(percent, 1, 25, 'txDutyPercent');
    }
    return _write('SET_TX_DUTY=$percent');
  }

  Future<void> setTxFrequency(int hertz) {
    if (hertz < 500 || hertz > 50000) {
      throw RangeError.range(hertz, 500, 50000, 'txFrequencyHz');
    }
    return _write('SET_TX_FREQ=$hertz');
  }

  Future<void> setMagThreshold(double gauss) {
    if (!gauss.isFinite || gauss < 0.0005 || gauss > 2.0) {
      throw ArgumentError.value(
        gauss,
        'magThresholdG',
        'must be between 0.0005 and 2.0 G',
      );
    }
    return _write('SET_MAG_THRESHOLD=${gauss.toStringAsFixed(5)}');
  }

  Future<void> calibrateMagnetometer() => _write('CAL_MAG');
  Future<void> groundBalance() => _write('CAL_GROUND_BALANCE');

  Future<void> setGain(double value) {
    if (!value.isFinite || value < 0.25 || value > 8) {
      throw ArgumentError.value(value, 'gain', 'must be between 0.25 and 8.00');
    }
    return _write('SET_GAIN=${value.toStringAsFixed(2)}');
  }

  Future<void> setThreshold(int millivolts) {
    if (millivolts < 1 || millivolts > 3000) {
      throw RangeError.range(millivolts, 1, 3000, 'threshold');
    }
    return _write('SET_THRESHOLD=$millivolts');
  }

  Future<void> setAds1256Pga(int gain) {
    if (!const {1, 2, 4, 8, 16, 32, 64}.contains(gain)) {
      throw ArgumentError.value(
        gain,
        'gain',
        'ADS1256 PGA must be 1, 2, 4, 8, 16, 32, or 64',
      );
    }
    return _write('SET_ADS_PGA=$gain');
  }

  Future<void> teachCurrentSample() => _write('TEACH_SAMPLE');

  Future<void> _write(String command, {bool waitForAck = true}) {
    final operation = _commandQueue.then((_) async {
      if (!_connected) {
        throw StateError('Connect to the ESP32 before sending commands.');
      }
      Completer<void>? acknowledgement;
      if (waitForAck) {
        acknowledgement = Completer<void>();
        _pendingAck = acknowledgement;
        _pendingCommand = command;
      }
      try {
        await FlutterBluetoothSerial.write('$command\n');
        if (acknowledgement != null) {
          await acknowledgement.future.timeout(
            const Duration(seconds: 2),
            onTimeout: () =>
                throw TimeoutException('No ESP32 acknowledgment for $command.'),
          );
        }
      } finally {
        if (identical(_pendingAck, acknowledgement)) {
          _pendingAck = null;
          _pendingCommand = null;
        }
      }
    });
    _commandQueue = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> disconnect() async {
    final pending = _pendingAck;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(
        StateError(
          'Bluetooth disconnected before the ESP32 acknowledged the command.',
        ),
      );
    }
    _connected = false;
    _deviceAddress = null;
    try {
      await FlutterBluetoothSerial.disconnect();
    } catch (_) {
      // Disconnect is idempotent from the app's point of view.
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _telemetry.close();
  }
}
