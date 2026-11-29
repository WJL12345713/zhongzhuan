import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

const DIAG_FILE_NAME: string = 'vpn_diag.log';
const MAX_DIAG_BYTES: number = 64 * 1024;
const KEEP_DIAG_BYTES: number = 32 * 1024;

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

function pad3(n: number): string {
  if (n < 10) return `00${n}`;
  if (n < 100) return `0${n}`;
  return `${n}`;
}

function formatNow(): string {
  const d = new Date();
  return `${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}:${pad2(d.getSeconds())}.${pad3(d.getMilliseconds())}`;
}

export class DiagLog {
  private static encoder: util.TextEncoder = new util.TextEncoder();
  private static decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });

  private static getPath(context: common.Context | undefined): string {
    const dir = context?.filesDir ?? '';
    return dir.length > 0 ? `${dir}/${DIAG_FILE_NAME}` : '';
  }

  static record(context: common.Context | undefined, source: 'UI' | 'VPN', event: string, detail: string = ''): void {
    const filePath = DiagLog.getPath(context);
    if (filePath.length === 0) {
      return;
    }
    const cleanDetail = detail.replace(/[\r\n]+/g, ' ').trim();
    const line = cleanDetail.length > 0
      ? `${formatNow()} [${source}] ${event} | ${cleanDetail}\n`
      : `${formatNow()} [${source}] ${event}\n`;
    try {
      const file = fs.openSync(filePath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.APPEND);
      try {
        const bytes = DiagLog.encoder.encodeInto(line);
        const outBuf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
        fs.writeSync(file.fd, outBuf);
      } finally {
        fs.closeSync(file.fd);
      }
    } catch (_) {
      // ignore diagnostic write errors
    }
  }

  static trimIfNeeded(context: common.Context | undefined): void {
    const filePath = DiagLog.getPath(context);
    if (filePath.length === 0) {
      return;
    }
    try {
      if (!fs.accessSync(filePath)) {
        return;
      }
      const stat = fs.statSync(filePath);
      if (stat.size <= MAX_DIAG_BYTES) {
        return;
      }
      const startOffset = stat.size - KEEP_DIAG_BYTES;
      const file = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
      let tailText = '';
      try {
        const buf = new ArrayBuffer(KEEP_DIAG_BYTES);
        const readLen = fs.readSync(file.fd, buf, { offset: startOffset });
        tailText = DiagLog.decoder.decodeToString(new Uint8Array(buf, 0, readLen));
      } finally {
        fs.closeSync(file.fd);
      }
      const firstNl = tailText.indexOf('\n');
      const trimmed = firstNl >= 0 ? tailText.substring(firstNl + 1) : tailText;
      const outFile = fs.openSync(filePath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        const bytes = DiagLog.encoder.encodeInto(trimmed);
        const outBuf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
        fs.writeSync(outFile.fd, outBuf);
      } finally {
        fs.closeSync(outFile.fd);
      }
    } catch (_) {
      // ignore trim failure
    }
  }

  static async readTail(context: common.Context | undefined, maxLines: number = 120): Promise<string[]> {
    const filePath = DiagLog.getPath(context);
    if (filePath.length === 0) {
      return [];
    }
    try {
      if (!await fs.access(filePath)) {
        return [];
      }
      const stat = await fs.stat(filePath);
      if (stat.size <= 0) {
        return [];
      }
      const readSize = Math.min(stat.size, MAX_DIAG_BYTES);
      const offset = stat.size - readSize;
      const file = await fs.open(filePath, fs.OpenMode.READ_ONLY);
      let content = '';
      try {
        const buf = new ArrayBuffer(readSize);
        const n = await fs.read(file.fd, buf, { offset });
        content = DiagLog.decoder.decodeToString(new Uint8Array(buf, 0, n));
      } finally {
        await fs.close(file.fd);
      }
      const lines = content.split(/\r?\n/).filter((l: string) => l.length > 0);
      if (lines.length <= maxLines) {
        return lines;
      }
      return lines.slice(lines.length - maxLines);
    } catch (_) {
      return [];
    }
  }

  static async clear(context: common.Context | undefined): Promise<void> {
    const filePath = DiagLog.getPath(context);
    if (filePath.length === 0) {
      return;
    }
    try {
      if (await fs.access(filePath)) {
        await fs.unlink(filePath);
      }
    } catch (_) {
      // ignore
    }
  }
}
