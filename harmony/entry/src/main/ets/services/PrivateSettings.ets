import { asset } from '@kit.AssetStoreKit';
import { buffer } from '@kit.ArkTS';

export const WECHAT: string = 'bit-charge.wechat';
export const ROBOT: string = 'bit-charge.feishu';

export interface Robot {
  hook: string;
  secret: string;
}

export function bytes(value: string): Uint8Array {
  return new Uint8Array(buffer.from(value, 'utf-8').buffer);
}
function query(slot: string): asset.AssetMap {
  const q: asset.AssetMap = new Map();
  q.set(asset.Tag.ALIAS, bytes(slot));
  return q;
}
export async function present(slot: string): Promise<boolean> {
  const q = query(slot);
  q.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
  try {
    return (await asset.query(q)).length > 0;
  } catch (error) {
    return false;
  }
}
export async function savePrivate(slot: string, text: string): Promise<void> {
  try {
    const fields = query(slot);
    fields.set(asset.Tag.ACCESSIBILITY, slot === WECHAT ?
      asset.Accessibility.DEVICE_UNLOCKED : asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    fields.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    fields.set(asset.Tag.SECRET, bytes(text));
    await asset.add(fields);
  } catch (error) {
    throw new Error('save private setting');
  }
}
export async function readPrivate(slot: string): Promise<string> {
  try {
    const q = query(slot);
    q.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    const records = await asset.query(q);
    if (records.length !== 1) throw new Error('private setting');
    const raw = records[0].get(asset.Tag.SECRET) as Uint8Array;
    return buffer.from(raw).toString('utf-8');
  } catch (error) {
    throw new Error('read private setting');
  }
}
export async function forgetPrivate(slot: string): Promise<void> {
  try {
    await asset.remove(query(slot));
  } catch (error) {
    throw new Error('remove private setting');
  }
}
