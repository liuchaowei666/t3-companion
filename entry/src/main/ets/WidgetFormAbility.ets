import { Want } from '@kit.AbilityKit'
import { FormExtensionAbility, formBindingData, formInfo } from '@kit.FormKit'
import { trackForm, updateCard, widgetBinding } from './WidgetStore'

export default class WidgetFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const id = want.parameters?.[formInfo.FormParam.IDENTITY_KEY]
    if (typeof id === 'string') trackForm(this.context, id, true)
    return widgetBinding(this.context)
  }

  onUpdateForm(formId: string): void {
    trackForm(this.context, formId, true)
    updateCard(formId, widgetBinding(this.context))
  }

  onRemoveForm(formId: string): void {
    trackForm(this.context, formId, false)
  }

  onFormEvent(formId: string, _message: string): void {
    this.onUpdateForm(formId)
  }
}
