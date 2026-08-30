import { Platform } from 'react-native';

export const colors = {
  canvas: '#F5F8F7',
  surface: '#FFFFFF',
  surfaceMuted: '#EDF3F1',
  ink: '#14211E',
  inkMuted: '#4D605A',
  inkSubtle: '#677A74',
  border: '#D6E0DD',
  borderStrong: '#A9BAB4',
  accent: '#0B6759',
  accentPressed: '#084C42',
  accentTint: '#E4F2EE',
  onAccent: '#FFFFFF',
  successText: '#17623F',
  successSurface: '#E8F5ED',
  warningText: '#805400',
  warningSurface: '#FFF3D2',
  dangerText: '#9B2C2C',
  dangerSurface: '#FBECEC',
  infoText: '#245B80',
  infoSurface: '#E8F2F8',
} as const;

export const spacing = {
  xxs: 4,
  xs: 8,
  sm: 12,
  md: 16,
  lg: 24,
  xl: 32,
  xxl: 40,
} as const;

export const radii = {
  small: 6,
  medium: 8,
  status: 999,
} as const;

export const typography = {
  family: Platform.select({ ios: 'System', android: 'sans-serif', default: 'system-ui' }),
  size: { caption: 12, small: 14, body: 16, lead: 18, title: 28 },
  weight: { regular: '400', medium: '500', semibold: '600' },
} as const;

export const touchTarget = { minimum: 44 } as const;

