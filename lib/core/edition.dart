import 'package:flutter/services.dart';

/// D-40: MICBOL Player Plus (built with `--flavor plus`, shared outside Google Play) has the video downloader.
/// A compile-time constant: in the Google Play edition every `if (isPlus)` part — the downloader screens, menu line,
/// route and shared-link listener — is left out of the app completely (verify.sh checks the Play APK).
const bool isPlus = appFlavor == 'plus';
