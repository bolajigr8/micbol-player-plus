import 'package:flutter/foundation.dart';

/// The S1 "Test lab" exists only in debug builds, or in a release build made with
/// `--dart-define=MICBOL_LAB=true` (to measure real speed on the phone). Users never see it.
const bool kLabEnabled = kDebugMode || bool.fromEnvironment('MICBOL_LAB');
