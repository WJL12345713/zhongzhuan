import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { formatErrorMessage } from 'proxy_core';

export interface WebDavConfig {
  url: string;
  username: string;
  password: string;
  path: string;
}

export class BackupSyncService {
  static normalizeServerUrl(rawUrl: string): string {
    const trimmed = rawUrl.trim();
    if (trimmed.length === 0) {
      return '';
    }
    return trimmed.endsWith('/') ? trimmed : `${trimmed}/`;
  }

  static normalizeRemotePath(rawPath: string): string {
    const cleaned = rawPath.trim().replace(/\\/g, '/').replace(/^\/+/, '');
    return cleaned.length > 0 ? cleaned : 'FlClash/flclash-backup.json';
  }

  static buildTargetUrl(serverUrl: string, remotePath: string): string {
    const base = BackupSyncService.normalizeServerUrl(serverUrl);
    const rel = BackupSyncService.normalizeRemotePath(remotePath);
    if (base.length === 0) {
      throw new Error('请先填写 WebDAV 服务器地址');
    }
    if (!base.toLowerCase().startsWith('http://') && !base.toLowerCase().startsWith('https://')) {
      throw new Error('WebDAV 地址须以 http:// 或 https:// 开头');
    }
    const parts = rel.split('/').filter((seg: string) => seg.length > 0);
    const encoded = parts.map((seg: string) => encodeURIComponent(seg)).join('/');
    return `${base}${encoded}`;
  }

  private static authHeaders(cfg: WebDavConfig): rcp.RequestHeaders {
    const user = cfg.username.trim();
    const pass = cfg.password;
    if (user.length === 0 && pass.length === 0) {
      return {};
    }
    const raw = `${user}:${pass}`;
    const bytes = new util.TextEncoder().encodeInto(raw);
    const token = new util.Base64Helper().encodeToStringSync(bytes);
    return {
      'authorization': `Basic ${token}`
    };
  }

  private static createWebDavSession(): rcp.Session {
    return rcp.createSession({
      requestConfiguration: {
        transfer: {
          timeout: {
            connectMs: 10000,
            transferMs: 25000
          }
        }
      }
    });
  }

  private static decodeResponseText(resp: rcp.Response): string {
    if (!resp.body || resp.body.byteLength === 0) {
      return '';
    }
    return util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(new Uint8Array(resp.body));
  }

  static async testConnection(cfg: WebDavConfig): Promise<string> {
    const base = BackupSyncService.normalizeServerUrl(cfg.url);
    if (base.length === 0) {
      throw new Error('请先填写 WebDAV 服务器地址');
    }
    if (!base.toLowerCase().startsWith('http://') && !base.toLowerCase().startsWith('https://')) {
      throw new Error('WebDAV 地址须以 http:// 或 https:// 开头');
    }
    const session = BackupSyncService.createWebDavSession();
    try {
      const headers = BackupSyncService.authHeaders(cfg);
      headers['depth'] = '0';
      const req = new rcp.Request(base, 'PROPFIND', headers);
      let resp = await session.fetch(req);
      if (resp.statusCode === 405 || resp.statusCode === 501) {
        const optReq = new rcp.Request(base, 'OPTIONS', BackupSyncService.authHeaders(cfg));
        resp = await session.fetch(optReq);
      }
      if (resp.statusCode === 401 || resp.statusCode === 403) {
        throw new Error(`认证失败 (HTTP ${resp.statusCode})，请检查用户名或应用专用密码`);
      }
      if (resp.statusCode >= 200 && resp.statusCode < 400) {
        return `连接成功 (HTTP ${resp.statusCode})`;
      }
      throw new Error(`服务器返回 HTTP ${resp.statusCode}`);
    } catch (error) {
      throw new Error(formatErrorMessage(error as Object, 'WebDAV 连接失败'));
    } finally {
      try {
        session.close();
      } catch (_) {}
    }
  }

  static async uploadBackup(cfg: WebDavConfig, jsonContent: string): Promise<void> {
    const base = BackupSyncService.normalizeServerUrl(cfg.url);
    const rel = BackupSyncService.normalizeRemotePath(cfg.path);
    const targetUrl = BackupSyncService.buildTargetUrl(base, rel);
    const session = BackupSyncService.createWebDavSession();
    try {
      const segments = rel.split('/').filter((s: string) => s.length > 0);
      if (segments.length > 1) {
        let acc = '';
        for (let i = 0; i < segments.length - 1; i++) {
          acc += encodeURIComponent(segments[i]) + '/';
          try {
            const mkcolReq = new rcp.Request(`${base}${acc}`, 'MKCOL', BackupSyncService.authHeaders(cfg));
            await session.fetch(mkcolReq);
          } catch (_) {
            // ignore existing folder or server rejecting MKCOL
          }
        }
      }
      const headers = BackupSyncService.authHeaders(cfg);
      headers['content-type'] = 'application/json; charset=utf-8';
      const putReq = new rcp.Request(targetUrl, 'PUT', headers, jsonContent);
      const resp = await session.fetch(putReq);
      if (resp.statusCode === 401 || resp.statusCode === 403) {
        throw new Error(`认证失败 (HTTP ${resp.statusCode})`);
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw new Error(`上传失败 (HTTP ${resp.statusCode})`);
      }
    } catch (error) {
      throw new Error(formatErrorMessage(error as Object, 'WebDAV 上传失败'));
    } finally {
      try {
        session.close();
      } catch (_) {}
    }
  }

  static async downloadBackup(cfg: WebDavConfig): Promise<string> {
    const targetUrl = BackupSyncService.buildTargetUrl(cfg.url, cfg.path);
    const session = BackupSyncService.createWebDavSession();
    try {
      const req = new rcp.Request(targetUrl, 'GET', BackupSyncService.authHeaders(cfg));
      const resp = await session.fetch(req);
      if (resp.statusCode === 401 || resp.statusCode === 403) {
        throw new Error(`认证失败 (HTTP ${resp.statusCode})`);
      }
      if (resp.statusCode === 404) {
        throw new Error('云端未找到备份文件，请先执行一次备份上传');
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw new Error(`下载失败 (HTTP ${resp.statusCode})`);
      }
      const text = BackupSyncService.decodeResponseText(resp);
      if (text.trim().length === 0) {
        throw new Error('云端备份文件内容为空');
      }
      return text;
    } catch (error) {
      throw new Error(formatErrorMessage(error as Object, 'WebDAV 下载失败'));
    } finally {
      try {
        session.close();
      } catch (_) {}
    }
  }

  static async exportLocalJson(context: common.Context, jsonContent: string): Promise<boolean> {
    const docPicker = new picker.DocumentViewPicker(context);
    const saveOpts = new picker.DocumentSaveOptions();
    const now = new Date();
    const stamp = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, '0')}${String(now.getDate()).padStart(2, '0')}_${String(now.getHours()).padStart(2, '0')}${String(now.getMinutes()).padStart(2, '0')}`;
    saveOpts.newFileNames = [`flclash-backup-${stamp}.json`];
    saveOpts.fileSuffixChoices = ['.json'];
    const uris = await docPicker.save(saveOpts);
    if (!uris || uris.length === 0) {
      return false;
    }
    const targetUri = uris[0];
    const encoded = new util.TextEncoder().encodeInto(jsonContent);
    const buf = encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength) as ArrayBuffer;
    const file = await fs.open(targetUri, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      await fs.write(file.fd, buf);
    } finally {
      await fs.close(file.fd);
    }
    return true;
  }

  static async importLocalJson(context: common.Context): Promise<string | undefined> {
    const docPicker = new picker.DocumentViewPicker(context);
    const selectOpts = new picker.DocumentSelectOptions();
    selectOpts.maxSelectNumber = 1;
    selectOpts.fileSuffixFilters = ['.json'];
    const uris = await docPicker.select(selectOpts);
    if (!uris || uris.length === 0) {
      return undefined;
    }
    const file = await fs.open(uris[0], fs.OpenMode.READ_ONLY);
    try {
      const stat = await fs.stat(file.fd);
      if (stat.size <= 0 || stat.size > 20 * 1024 * 1024) {
        throw new Error('备份文件为空或超过 20MB 限制');
      }
      const buf = new ArrayBuffer(stat.size);
      await fs.read(file.fd, buf);
      return util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(new Uint8Array(buf));
    } finally {
      await fs.close(file.fd);
    }
  }
}
