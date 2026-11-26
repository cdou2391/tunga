import 'package:tunga/updates/app_restart.dart';

class FakeAppRestarter implements AppRestarter {
  int restarts = 0;
  bool fails = false;

  @override
  Future<void> restart() async {
    restarts++;
    if (fails) throw Exception('restart failed');
  }
}
