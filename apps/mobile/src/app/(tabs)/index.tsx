import { View } from 'react-native';

import {
  ActionRow,
  AppScreen,
  OperationalPulse,
  SectionHeading,
} from '@/components/mobile-ui';
import { operationalActions, pulseItems } from '@/data/synthetic-operations';
import { copy } from '@/i18n';

export default function TodayScreen() {
  return (
    <AppScreen eyebrow={copy.today.eyebrow} title={copy.today.title}>
      <SectionHeading title={copy.today.pulseHeading} />
      <OperationalPulse items={pulseItems} />

      <SectionHeading
        title={copy.today.actionHeading}
        description={copy.today.actionDescription}
      />
      <View>
        {operationalActions.map((action, index) => (
          <ActionRow
            key={action.id}
            action={action}
            showDivider={index < operationalActions.length - 1}
          />
        ))}
      </View>
    </AppScreen>
  );
}

