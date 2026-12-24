import 'dart:async';

/// Decides when a playback error is worth a message (phone test round 3).
///
/// The engine often reports errors that don't matter: on many phones the hardware decoder refuses a file, another
/// one takes over, and the file plays on. So an error is only told to the person when the file then doesn't move for
/// [grace], or when it is left (next song, closed) without having moved. At most once per file.
class ErrorGate {
  ErrorGate(this._report, {this.grace = const Duration(seconds: 3)});

  final void Function() _report;
  final Duration grace;

  Timer? _timer;
  Duration _at = Duration.zero;
  bool _moved = false;
  int _item = 0;
  int _reportedFor = -1;

  /// A new file starts. An error of the file before that never played is still told.
  void newItem() {
    if (_timer != null) {
      _timer!.cancel();
      _timer = null;
      if (!_moved) _tell(_item);
    }
    _item++;
  }

  void error(Duration position) {
    if (_reportedFor == _item || _timer != null) return;
    _at = position;
    _moved = false;
    final item = _item;
    _timer = Timer(grace, () {
      _timer = null;
      if (!_moved) _tell(item);
    });
  }

  /// The playing position; a file that moves on after an error is fine.
  void position(Duration position) {
    if (_timer != null && position > _at + const Duration(milliseconds: 300)) _moved = true;
  }

  void dispose() => _timer?.cancel();

  void _tell(int item) {
    if (_reportedFor == item) return;
    _reportedFor = item;
    _report();
  }
}
