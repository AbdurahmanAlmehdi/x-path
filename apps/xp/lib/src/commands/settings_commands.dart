import 'package:args/command_runner.dart';
import 'package:xp/src/commands/xp_command.dart';
import 'package:xp/src/context.dart';
import 'package:xp/src/exit_codes.dart';
import 'package:xp_client/xp_client.dart';

/// `xp settings`: the settings of the engine.
Command<int> settingsCommand(XpContext context) => XpGroup(
  context,
  'settings',
  'Show or change the settings of the engine.',
  [SettingsPublicUrlCommand(context)],
);

/// `xp settings public-url [<url> | --clear]`.
class SettingsPublicUrlCommand extends XpCommand {
  new(super.context) {
    argParser.addFlag(
      'clear',
      negatable: false,
      help: 'Forget the public URL.',
    );
  }

  @override
  String get name => 'public-url';

  @override
  String get description =>
      'Show or set the HTTPS address browsers reach the engine at through a '
      'proxy. Browsers sign in to the dashboard on the engine machine, or '
      'through it.';

  @override
  String get invocation => 'xp settings public-url [<url> | --clear]';

  @override
  Future<int> execute(XpClient client) async {
    final url = await showOrSetUrl(client.publicUrl, client.setPublicUrl);
    emit(url.toJson(), () {
      final set = url.url;
      if (set == null) {
        return 'No public URL is set: browsers sign in to the dashboard on '
            'the engine machine only. Set one: xp settings public-url <url>';
      }
      return 'Browsers reach the engine at $set.';
    });
    return XpExit.ok;
  }
}
