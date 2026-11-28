import { Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { WidgetSyncService } from '../service/WidgetSyncService';

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const rawId = want.parameters?.[formInfo.FormParam.IDENTITY_KEY];
    const formId = rawId !== undefined && rawId !== null ? String(rawId) : '';
    if (formId.length > 0) {
      this.syncAddedForm(formId).catch(() => {});
    }
    return formBindingData.createFormBindingData(WidgetSyncService.createDefaultState());
  }

  private async syncAddedForm(formId: string): Promise<void> {
    await WidgetSyncService.registerFormId(this.context, formId);
    await WidgetSyncService.refreshSingleForm(this.context, formId);
  }

  onUpdateForm(formId: string): void {
    WidgetSyncService.refreshSingleForm(this.context, formId).catch(() => {});
  }

  onRemoveForm(formId: string): void {
    WidgetSyncService.unregisterFormId(this.context, formId).catch(() => {});
  }

  onAcquireFormState(_want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }
}
