import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export interface ThemePalette {
  id: string;
  name: string;
  swatch: string;
  pageBg: string;
  surfaceBg: string;
  surfaceVariant: string;
  cardBg: string;
  selectedBg: string;
  selectedBorder: string;
  primary: string;
  onPrimary: string;
  primaryContainer: string;
  onPrimaryContainer: string;
  textPrimary: string;
  textSecondary: string;
  chipBg: string;
  divider: string;
  success: string;
  warning: string;
  danger: string;
}

export interface ThemePreset {
  id: string;
  name: string;
  swatch: string;
  primaryLight: string;
  primaryDark: string;
  containerLight: string;
  onContainerLight: string;
  containerDark: string;
  onContainerDark: string;
  selectedTintLight: string;
  selectedTintDark: string;
}

const PRESETS: ThemePreset[] = [
  {
    id: 'indigo',
    name: '紫罗兰 (FlClash)',
    swatch: '#6750A4',
    primaryLight: '#6750A4',
    primaryDark: '#D0BCFF',
    containerLight: '#EADDFF',
    onContainerLight: '#21005D',
    containerDark: '#4F378B',
    onContainerDark: '#EADDFF',
    selectedTintLight: '#F3EDFF',
    selectedTintDark: '#2B2240'
  },
  {
    id: 'blue',
    name: '海盐蓝',
    swatch: '#1A73E8',
    primaryLight: '#1A73E8',
    primaryDark: '#9ECAFF',
    containerLight: '#D3E3FD',
    onContainerLight: '#041E49',
    containerDark: '#004A77',
    onContainerDark: '#D3E3FD',
    selectedTintLight: '#EDF4FF',
    selectedTintDark: '#17293D'
  },
  {
    id: 'teal',
    name: '薄荷青',
    swatch: '#00796B',
    primaryLight: '#00796B',
    primaryDark: '#80CBC4',
    containerLight: '#CCF2EA',
    onContainerLight: '#00201C',
    containerDark: '#005047',
    onContainerDark: '#CCF2EA',
    selectedTintLight: '#E8F7F4',
    selectedTintDark: '#132C28'
  },
  {
    id: 'amber',
    name: '琥珀金',
    swatch: '#C26A00',
    primaryLight: '#B45309',
    primaryDark: '#FBBF24',
    containerLight: '#FEF3C7',
    onContainerLight: '#2E1500',
    containerDark: '#6B3800',
    onContainerDark: '#FEF3C7',
    selectedTintLight: '#FFF8E6',
    selectedTintDark: '#2F2312'
  },
  {
    id: 'rose',
    name: '绯樱粉',
    swatch: '#C2185B',
    primaryLight: '#C2185B',
    primaryDark: '#F48FB1',
    containerLight: '#FCE4EC',
    onContainerLight: '#3B0018',
    containerDark: '#7A0E3A',
    onContainerDark: '#FCE4EC',
    selectedTintLight: '#FFF0F5',
    selectedTintDark: '#361A25'
  },
  {
    id: 'slate',
    name: '极简灰',
    swatch: '#475569',
    primaryLight: '#334155',
    primaryDark: '#CBD5E1',
    containerLight: '#E2E8F0',
    onContainerLight: '#0F172A',
    containerDark: '#334155',
    onContainerDark: '#F1F5F9',
    selectedTintLight: '#F1F5F9',
    selectedTintDark: '#232A35'
  }
];

export class ThemeService {
  static presets(): ThemePreset[] {
    return PRESETS;
  }

  static resolveDark(themeMode: string, systemDark: boolean): boolean {
    if (themeMode === 'dark') {
      return true;
    }
    if (themeMode === 'light') {
      return false;
    }
    return systemDark;
  }

  static getPalette(themeId: string, isDark: boolean, pureBlack: boolean): ThemePalette {
    let preset = PRESETS[0];
    for (let i = 0; i < PRESETS.length; i++) {
      if (PRESETS[i].id === themeId) {
        preset = PRESETS[i];
        break;
      }
    }

    if (isDark) {
      return {
        id: preset.id,
        name: preset.name,
        swatch: preset.swatch,
        pageBg: pureBlack ? '#000000' : '#111318',
        surfaceBg: pureBlack ? '#0D0F12' : '#191C22',
        surfaceVariant: pureBlack ? '#16191E' : '#232730',
        cardBg: pureBlack ? '#121519' : '#1E222A',
        selectedBg: preset.selectedTintDark,
        selectedBorder: preset.primaryDark,
        primary: preset.primaryDark,
        onPrimary: '#111318',
        primaryContainer: preset.containerDark,
        onPrimaryContainer: preset.onContainerDark,
        textPrimary: '#F1F3F6',
        textSecondary: '#9CA3AF',
        chipBg: pureBlack ? '#1B1F26' : '#282D37',
        divider: '#2A2F3A',
        success: '#34D399',
        warning: '#FBBF24',
        danger: '#F87171'
      };
    }

    return {
      id: preset.id,
      name: preset.name,
      swatch: preset.swatch,
      pageBg: '#F4F6FA',
      surfaceBg: '#FFFFFF',
      surfaceVariant: '#EAEFF7',
      cardBg: '#FFFFFF',
      selectedBg: preset.selectedTintLight,
      selectedBorder: preset.primaryLight,
      primary: preset.primaryLight,
      onPrimary: '#FFFFFF',
      primaryContainer: preset.containerLight,
      onPrimaryContainer: preset.onContainerLight,
      textPrimary: '#181B20',
      textSecondary: '#64748B',
      chipBg: '#EEF2F7',
      divider: '#E2E8F0',
      success: '#10B981',
      warning: '#D97706',
      danger: '#DC2626'
    };
  }

  static async applySystemBars(context: common.Context, palette: ThemePalette, isDark: boolean): Promise<void> {
    try {
      const win = await window.getLastWindow(context);
      await win.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: isDark ? '#F1F3F6' : '#181B20',
        navigationBarContentColor: isDark ? '#F1F3F6' : '#181B20'
      });
    } catch (_) {
      // ignore if window is not ready
    }
  }
}
