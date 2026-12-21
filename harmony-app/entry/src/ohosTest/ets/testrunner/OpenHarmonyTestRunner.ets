import { abilityDelegatorRegistry, TestRunner } from '@kit.TestKit';
import { UIAbility, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { resourceManager } from '@kit.LocalizationKit';
import { util } from '@kit.ArkTS';

const TAG: string = 'LinDoTestRunner';
const MOCK_JSON_PATH: string = 'mock/mock-config.json';

function onAbilityCreateCallback(data: UIAbility): void {
  hilog.info(0x0000, TAG, 'TestAbility created: %{public}s', data.context.abilityInfo.name);
}

function addAbilityMonitorCallback(err: BusinessError): void {
  if (err && err.code) {
    hilog.error(0x0000, TAG, 'addAbilityMonitor failed: %{public}d %{public}s', err.code, err.message);
  }
}

function parseMockList(jsonStr: string): Record<string, string> {
  const result: Record<string, string> = {};
  try {
    const parsed: Object = JSON.parse(jsonStr) as Object;
    const entries: [string, Object][] = Object.entries(parsed);
    for (let i: number = 0; i < entries.length; i++) {
      const key: string = entries[i][0];
      const val: Record<string, Object> = entries[i][1] as Record<string, Object>;
      if (val && typeof val['source'] === 'string') {
        result[key] = val['source'] as string;
      }
    }
  } catch (err) {
    hilog.warn(0x0000, TAG, 'parseMockList ignored error');
  }
  return result;
}

async function applyMockConfigIfPresent(
  delegator: abilityDelegatorRegistry.AbilityDelegator,
  resMgr: resourceManager.ResourceManager
): Promise<void> {
  try {
    const rawFile: Uint8Array = resMgr.getRawFileContentSync(MOCK_JSON_PATH);
    const mockStr: string = util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(rawFile);
    const mockMap: Record<string, string> = parseMockList(mockStr);
    if (Object.keys(mockMap).length > 0) {
      delegator.setMockList(mockMap);
    }
  } catch (err) {
    hilog.info(0x0000, TAG, 'No mock-config.json applied (optional).');
  }
}

export default class OpenHarmonyTestRunner implements TestRunner {
  onPrepare(): void {
    hilog.info(0x0000, TAG, 'OpenHarmonyTestRunner onPrepare');
  }

  async onRun(): Promise<void> {
    hilog.info(0x0000, TAG, 'OpenHarmonyTestRunner onRun');
    const args: abilityDelegatorRegistry.AbilityDelegatorArgs = abilityDelegatorRegistry.getArguments();
    const delegator: abilityDelegatorRegistry.AbilityDelegator = abilityDelegatorRegistry.getAbilityDelegator();
    const moduleName: string = args.parameters['-m'] ?? 'entry_test';
    const useMock: boolean = (args.parameters['-s useMock'] ?? args.parameters['useMock'] ?? '') === 'true';
    if (useMock) {
      try {
        const moduleCtx = delegator.getAppContext().getApplicationContext().createModuleContext(moduleName);
        await applyMockConfigIfPresent(delegator, moduleCtx.resourceManager);
      } catch (err) {
        hilog.warn(0x0000, TAG, 'createModuleContext skipped');
      }
    } else {
      hilog.info(0x0000, TAG, 'Using real native NAPI modules for ohosTest');
    }

    const bundleName: string = args.bundleName;
    const testAbilityName: string = 'TestAbility';
    const monitor: abilityDelegatorRegistry.AbilityMonitor = {
      abilityName: testAbilityName,
      onAbilityCreate: onAbilityCreateCallback,
      moduleName: moduleName
    };
    delegator.addAbilityMonitor(monitor, addAbilityMonitorCallback);

    const want: Want = {
      bundleName: bundleName,
      abilityName: testAbilityName,
      moduleName: moduleName
    };
    delegator.startAbility(want, (err: BusinessError) => {
      if (err && err.code) {
        hilog.error(0x0000, TAG, 'startAbility TestAbility failed: %{public}d %{public}s', err.code, err.message);
      }
    });
  }
}
