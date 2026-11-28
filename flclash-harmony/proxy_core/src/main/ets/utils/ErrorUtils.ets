import { BusinessError } from '@kit.BasicServicesKit';
import { JSON } from '@kit.ArkTS';

const HTTP_ERROR_MAP: Record<number, string> = {
  2300003: '订阅链接格式无效 (code=2300003)',
  2300006: 'DNS 解析失败，无法解析订阅域名 (code=2300006)',
  2300007: '无法连接到订阅服务器，请检查网络或代理环境 (code=2300007)',
  2300028: '连接或下载超时，当前网络可能无法直连该订阅域名，请切换网络或改用“本地文件 / 直接粘贴配置内容”导入 (code=2300028)',
  2300035: 'SSL/TLS 握手失败，服务器协议不兼容或连接被重置 (code=2300035)',
  2300052: '订阅服务器返回空响应 (code=2300052)',
  2300056: '接收订阅数据中断 (code=2300056)',
  2300060: 'SSL 证书校验失败 (code=2300060)',
  2300999: '网络栈内部错误 (code=2300999)'
};

export function formatErrorMessage(
  error: Object | string | undefined | null,
  fallback: string = '操作失败'
): string {
  if (error === undefined || error === null) {
    return fallback;
  }
  if (typeof error === 'string') {
    const trimmed = error.trim();
    return trimmed.length > 0 && trimmed !== '[object Object]' ? trimmed : fallback;
  }

  const bErr = error as BusinessError;
  if (bErr && typeof bErr.code === 'number') {
    const mapped = HTTP_ERROR_MAP[bErr.code];
    if (mapped) {
      return mapped;
    }
    const rawMsg = typeof bErr.message === 'string' ? bErr.message.trim() : '';
    const detail = rawMsg.length > 0 && rawMsg !== '[object Object]' ? rawMsg : '系统错误';
    return `${detail} (code=${bErr.code})`;
  }

  if (error instanceof Error) {
    const msg = error.message ? error.message.trim() : '';
    if (msg.length > 0 && msg !== '[object Object]') {
      return msg;
    }
  }

  try {
    const json = JSON.stringify(error);
    if (json && json !== '{}' && json !== 'null' && json !== '[object Object]') {
      return json;
    }
  } catch (_) {
    // ignore stringify errors
  }

  return fallback;
}
