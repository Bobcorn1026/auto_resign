import 'package:auto_resign/services/process_runner.dart';
import 'package:auto_resign/services/xcode_account.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

const _teamsJson =
    '{"ACC":[{"teamID":"ABCDE12345","teamName":"T (Personal Team)",'
    '"isFreeProvisioningTeam":true,"teamType":"Personal Team"}]}';

void main() {
  group('parseTeams', () {
    test('one free team', () {
      final teams = XcodeAccount.parseTeams(_teamsJson);
      expect(teams, hasLength(1));
      expect(teams.single.id, 'ABCDE12345');
      expect(teams.single.name, 'T (Personal Team)');
      expect(teams.single.isFree, isTrue);
    });

    test('empty object gives no teams', () {
      expect(XcodeAccount.parseTeams('{}'), isEmpty);
    });
  });

  group('parseIdentity', () {
    test('finds Apple Development identity', () {
      const out =
          '  1) 8565DFEC63C49FD6CFBFCAC48180CFE0D9BC1D90 '
          '"Apple Development: someone@example.com (AB12CD34EF)"\n'
          '     1 valid identities found';
      final id = XcodeAccount.parseIdentity(out)!;
      expect(id.sha1, '8565DFEC63C49FD6CFBFCAC48180CFE0D9BC1D90');
      expect(id.name, 'Apple Development: someone@example.com (AB12CD34EF)');
    });

    test('null for distribution only', () {
      const out =
          '  1) 8565DFEC63C49FD6CFBFCAC48180CFE0D9BC1D90 '
          '"Apple Distribution: Someone (AB12CD34EF)"\n'
          '     1 valid identities found';
      expect(XcodeAccount.parseIdentity(out), isNull);
    });

    test('null for nothing', () {
      expect(
        XcodeAccount.parseIdentity('     0 valid identities found'),
        isNull,
      );
      expect(XcodeAccount.parseIdentity(''), isNull);
    });
  });

  group('readTeam', () {
    test('returns the team from Xcode defaults', () async {
      final runner = FakeProcessRunner(
        (_, _, _) => const ProcResult(0, _teamsJson, ''),
      );
      final team = await XcodeAccount(runner).readTeam();
      expect(team?.id, 'ABCDE12345');
    });

    test('null when command fails', () async {
      final runner = FakeProcessRunner(
        (_, _, _) => const ProcResult(1, '', 'error'),
      );
      expect(await XcodeAccount(runner).readTeam(), isNull);
    });
  });
}
