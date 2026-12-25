/*
 * 轻量键值存储（对应 Android SharedPreferences）
 */
import dataPreferences from '@ohos.data.preferences';
import common from '@ohos.app.ability.common';

export class Store {
  private static cache: Map<string, dataPreferences.Preferences> = new Map();

  static async get(context: common.UIAbilityContext, name: string): Promise<dataPreferences.Preferences> {
    const cached: dataPreferences.Preferences | undefined = Store.cache.get(name);
    if (cached !== undefined) {
      return cached;
    }
    const prefs: dataPreferences.Preferences = await dataPreferences.getPreferences(context, { name: name });
    Store.cache.set(name, prefs);
    return prefs;
  }

  static async putInt(context: common.UIAbilityContext, name: string, key: string, value: number): Promise<void> {
    const prefs: dataPreferences.Preferences = await Store.get(context, name);
    await prefs.put(key, value);
    await prefs.flush();
  }

  static async putString(context: common.UIAbilityContext, name: string, key: string, value: string): Promise<void> {
    const prefs: dataPreferences.Preferences = await Store.get(context, name);
    await prefs.put(key, value);
    await prefs.flush();
  }

  static async getInt(context: common.UIAbilityContext, name: string, key: string, def: number): Promise<number> {
    const prefs: dataPreferences.Preferences = await Store.get(context, name);
    const v: dataPreferences.ValueType = await prefs.get(key, def);
    return typeof v === 'number' ? v : def;
  }

  static async getString(context: common.UIAbilityContext, name: string, key: string, def: string): Promise<string> {
    const prefs: dataPreferences.Preferences = await Store.get(context, name);
    const v: dataPreferences.ValueType = await prefs.get(key, def);
    return typeof v === 'string' ? v : def;
  }
}
