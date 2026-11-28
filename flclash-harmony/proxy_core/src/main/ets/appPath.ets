import { Context } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import { formatErrorMessage } from './utils/ErrorUtils';

const profilesDirectoryName = "/profiles";

async function ensureDir(dir: string): Promise<void> {
  if (await fs.access(dir, fs.AccessModeType.EXIST)) {
    return;
  }
  try {
    await fs.mkdir(dir, true);
  } catch (e) {
    if (!await fs.access(dir, fs.AccessModeType.EXIST)) {
      throw new Error(formatErrorMessage(e as Object, '创建目录失败'));
    }
  }
}

export async function getHome(context: Context | undefined): Promise<string> {
  const base = context?.filesDir ?? '';
  const home = base + "/FlClash";
  await ensureDir(home);
  return home;
}

export async function getProfilesPath(context: Context | undefined): Promise<string> {
  const dir = await getHome(context) + profilesDirectoryName;
  await ensureDir(dir);
  return dir;
}

export async function getProfilePath(context: Context | undefined, id: string) {
  return await getProfileDir(context, id) + `/config.yaml`;
}

export async function getProfileDir(context: Context | undefined, id: string) {
  const directory = await getProfilesPath(context);
  const target = directory + `/${id}`;
  // 兼容ClashMeta 核心的文件目录
  await ensureDir(target);
  return target;
}
