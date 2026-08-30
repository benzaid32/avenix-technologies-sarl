export const color = {
  canvas: "#F4F7F6",
  surface: "#FFFFFF",
  surfaceSubtle: "#EEF3F1",
  ink: "#14201C",
  inkMuted: "#5F6F68",
  border: "#D5DEDA",
  accent: "#0B6B58",
  accentStrong: "#075345",
  current: "#246B96",
  success: "#2E7656",
  warning: "#A15F0A",
  danger: "#B33A32",
} as const;

export const space = {
  1: 4,
  2: 8,
  3: 12,
  4: 16,
  5: 24,
  6: 32,
  7: 48,
} as const;

export const radius = {
  control: 6,
  panel: 8,
  round: 999,
} as const;

export const typography = {
  familyLatin: "Noto Sans",
  familyArabic: "Noto Sans Arabic UI",
  size: {
    caption: 12,
    small: 13,
    body: 15,
    title: 19,
    heading: 24,
  },
  weight: {
    regular: 400,
    medium: 500,
    semibold: 600,
  },
} as const;

export const motion = {
  quick: 120,
  standard: 180,
  deliberate: 240,
} as const;
