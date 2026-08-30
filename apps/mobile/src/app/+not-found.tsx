import { router } from 'expo-router';

import { AppScreen, InfoPanel, PrimaryButton } from '@/components/mobile-ui';

export default function NotFoundScreen() {
  return (
    <AppScreen eyebrow="Navigation" title="Page introuvable">
      <InfoPanel
        title="Route inconnue"
        body="Cette page ne fait pas partie du scaffold mobile contrôlé."
        tone="warning"
      />
      <PrimaryButton label="Retour à aujourd’hui" onPress={() => router.replace('/')} />
    </AppScreen>
  );
}

