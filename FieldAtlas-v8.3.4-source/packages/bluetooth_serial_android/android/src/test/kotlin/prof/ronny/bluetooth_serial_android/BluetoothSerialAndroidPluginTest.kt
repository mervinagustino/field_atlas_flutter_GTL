package prof.ronny.bluetooth_serial_android

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.test.Test
import org.mockito.Mockito

internal class BluetoothSerialAndroidPluginTest {
  @Test
  fun unknownMethod_returnsNotImplemented() {
    val plugin = BluetoothSerialAndroidPlugin()
    val result = Mockito.mock(MethodChannel.Result::class.java)

    plugin.onMethodCall(MethodCall("unknownMethod", null), result)

    Mockito.verify(result).notImplemented()
  }
}
