import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { LinDoPalette } from './LinDoPalette';

// Only the device capability and manifest policy are immutable. The user can
// change lightweight mode at runtime. ArkUI manages the actual material level.
let supported: boolean | undefined = undefined;

export function useImmersiveGlass(lightweight: boolean): boolean {
  if (lightweight || deviceInfo.sdkApiVersion < 26) {
    return false;
  }
  if (supported === undefined) {
    try {
      supported = deviceInfo.apiAvailable('26.0.0') && uiMaterial.isImmersiveMaterialSupported() &&
        uiMaterial.getMaterialInfo().state !== uiMaterial.MaterialState.DISABLE;
    } catch (_) {
      supported = false;
    }
  }
  return supported;
}

// Leave strength to the OS. Use thin glass for navigation and thicker
// material for text over arbitrary content in popups and toasts.
type GlassRole = 'navigation' | 'popup';

// Lindo can use dark colors while the system is light (and vice versa).
// The labels use our palette, so the native backplate needs a matching tint.
function glassTint(dark: boolean): string {
  return dark ? '#A3101217' : '#ADFAFBFD';
}

export function immersiveMaterial(palette: LinDoPalette, role: GlassRole): uiMaterial.ImmersiveMaterial | undefined {
  if (!useImmersiveGlass(palette.isLightweight)) {
    return undefined;
  }
  if (deviceInfo.apiAvailable('26.0.0')) {
    return new uiMaterial.ImmersiveMaterial({
      style: role === 'popup' ? uiMaterial.ImmersiveStyle.THICK : uiMaterial.ImmersiveStyle.THIN,
      materialColor: role === 'navigation' ? glassTint(palette.isDark) : undefined,
      applyShadow: false
    });
  }
  return undefined;
}

// Toggle and Slider accept material directly, including outside a title bar.
// Clear the previous material explicitly when switching to lightweight mode.
export class ControlMaterial implements AttributeModifier<CommonAttribute> {
  private lightweight: boolean;

  constructor(lightweight: boolean) {
    this.lightweight = lightweight;
  }

  applyNormalAttribute(component: CommonAttribute): void {
    if (!useImmersiveGlass(false)) {
      return;
    }
    if (deviceInfo.apiAvailable('26.0.0')) {
      component.systemMaterial(this.lightweight ? uiMaterial.Material.empty : new uiMaterial.ImmersiveMaterial());
    }
  }
}

// Ordinary rows/buttons support systemMaterial inside a Navigation title only.
// Keep the original blur, tint, outline and shadow together on the fallback path.
export class TitleGlass implements AttributeModifier<CommonAttribute> {
  private palette: LinDoPalette;
  private background: ResourceColor;
  private border: BorderOptions;
  private shadow?: ShadowOptions;
  private interactive: boolean;
  private allowNative: boolean;

  constructor(palette: LinDoPalette, background: ResourceColor, border: BorderOptions,
    shadow?: ShadowOptions, interactive: boolean = false, allowNative: boolean = false) {
    this.palette = palette;
    this.background = background;
    this.border = border;
    this.shadow = shadow;
    this.interactive = interactive;
    this.allowNative = allowNative;
  }

  applyNormalAttribute(component: CommonAttribute): void {
    if (this.allowNative && useImmersiveGlass(this.palette.isLightweight)) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        component.systemMaterial(new uiMaterial.ImmersiveMaterial({
          style: this.shadow ? uiMaterial.ImmersiveStyle.REGULAR : uiMaterial.ImmersiveStyle.THIN,
          materialColor: glassTint(this.palette.isDark),
          applyShadow: false,
          interactive: this.interactive,
          lightEffect: this.interactive ? { color: undefined } : null
        }))
          .border(this.border);
        if (this.shadow !== undefined) {
          component.shadow(this.shadow);
        }
        return;
      }
    }
    component.backgroundColor(this.background)
      .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin,
        { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .border(this.border);
    if (!this.palette.isLightweight && this.shadow !== undefined) {
      component.shadow(this.shadow);
    }
  }
}
