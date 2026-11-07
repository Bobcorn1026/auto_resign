import 'dart:convert';

import 'process_runner.dart';

/// A development team Xcode is signed in to.
class Team {
  const Team({required this.id, required this.name, required this.isFree});

  final String id;
  final String name;
  final bool isFree;
}

/// A code signing identity in the login keychain.
class SigningIdentity {
  const SigningIdentity({required this.sha1, required this.name});

  final String sha1;
  final String name;
}

/// Reads the Apple ID team and certificate that Xcode set up.
/// The Apple ID password never passes through this app.
class XcodeAccount {
  XcodeAccount(this.runner);

  final ProcessRunner runner;

  /// The team Xcode signs with (prefers the free Personal Team), or null when
  /// Xcode has no account.
  Future<Team?> readTeam() async {
    final result = await runner.run('/bin/sh', [
      '-c',
      'defaults export com.apple.dt.Xcode - | '
          'plutil -extract IDEProvisioningTeamByIdentifier json -o - -',
    ]);
    if (!result.ok) return null;
    final teams = parseTeams(result.stdout);
    if (teams.isEmpty) return null;
    return teams.firstWhere((t) => t.isFree, orElse: () => teams.first);
  }

  /// The first "Apple Development" identity, or null.
  Future<SigningIdentity?> readIdentity() async {
    final result = await runner.run('/usr/bin/security', [
      'find-identity',
      '-v',
      '-p',
      'codesigning',
    ]);
    if (!result.ok) return null;
    return parseIdentity(result.stdout);
  }

  /// Parses the JSON of Xcode's `IDEProvisioningTeamByIdentifier` default:
  /// `{"<account id>": [{"teamID": ..., "teamName": ..., "isFreeProvisioningTeam": true}]}`.
  static List<Team> parseTeams(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! Map) return const [];
    return [
      for (final list in decoded.values)
        if (list is List)
          for (final t in list.whereType<Map>())
            if (t['teamID'] is String)
              Team(
                id: t['teamID'] as String,
                name: (t['teamName'] as String?) ?? '',
                isFree: t['isFreeProvisioningTeam'] == true,
              ),
    ];
  }

  /// Parses `security find-identity -v -p codesigning` output.
  static SigningIdentity? parseIdentity(String output) {
    final line = RegExp(
      r'^\s*\d+\)\s+([0-9A-F]{40})\s+"(Apple Development:[^"]*)"',
    );
    for (final l in output.split('\n')) {
      final m = line.firstMatch(l);
      if (m != null) {
        return SigningIdentity(sha1: m.group(1)!, name: m.group(2)!);
      }
    }
    return null;
  }
}
