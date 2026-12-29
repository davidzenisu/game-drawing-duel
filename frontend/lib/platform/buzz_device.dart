import 'package:flutter/services.dart';

/// Answered by `MainActivity`.
const _channel = MethodChannel('com.luvdav.drawing/buzz');

/// Buzzes the phone for [length], if it can.
void buzz(Duration length) => _channel.invokeMethod<void>('buzz', length.inMilliseconds).ignore();
