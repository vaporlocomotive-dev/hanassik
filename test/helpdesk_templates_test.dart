import 'package:flutter_test/flutter_test.dart';
import 'package:hanassik/hanassik_store.dart';
import 'package:hanassik/helpdesk_templates.dart';

void main() {
  test('helpdesk templates have distinct IDs and fit store limits', () {
    final templateIds =
        helpdeskTemplates.map((template) => template.id).toSet();
    expect(templateIds, hasLength(helpdeskTemplates.length));
    expect(
      templateIds,
      containsAll([
        'helpdesk-account-access',
        'helpdesk-network-vpn',
        'helpdesk-device-onboarding',
        'helpdesk-offboarding',
        'helpdesk-remote-setup',
        'helpdesk-remote-support',
        'helpdesk-remote-return',
        'helpdesk-hardware',
        'helpdesk-application',
        'helpdesk-service-incident',
      ]),
    );

    for (final template in helpdeskTemplates) {
      expect(template.id, startsWith('helpdesk-'));
      expect(template.title.trim(), isNotEmpty);
      expect(
        template.title.length,
        lessThanOrEqualTo(HanassikStore.maxTitleLength),
      );
      expect(template.steps, isNotEmpty);
      expect(
        template.steps.length,
        lessThanOrEqualTo(HanassikStore.maxStepsPerTemplate),
      );
      for (final step in template.steps) {
        expect(step.trim(), isNotEmpty);
        expect(step.length, lessThanOrEqualTo(HanassikStore.maxStepLength));
      }
    }
  });
}
