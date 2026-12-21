import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PUSH_KEY_HEX } from './PushSecret';

const TAG: string = 'PushCrypto';
const DOMAIN: number = 0x0001;

export interface PushMsg {
  title?: string;
  body?: string;
}

function hexToBytes(hex: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(hex.length / 2);
  for (let i = 0; i < hex.length / 2; i++) {
    out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function concat(a: Uint8Array | undefined, b: Uint8Array | undefined): Uint8Array {
  const la: number = a === undefined ? 0 : a.length;
  const lb: number = b === undefined ? 0 : b.length;
  const out: Uint8Array = new Uint8Array(la + lb);
  out.set(a === undefined ? new Uint8Array(0) : a, 0);
  out.set(b === undefined ? new Uint8Array(0) : b, la);
  return out;
}

// Sidecar payload format: base64( iv(16) || AES-256-CBC-PKCS7( json{title,body} ) ).
// Huawei's servers only ever see this ciphertext plus the push token.
export async function decryptPushMsg(b64: string): Promise<PushMsg> {
  const raw: Uint8Array = await new util.Base64Helper().decode(b64);
  const iv: Uint8Array = raw.subarray(0, 16);
  const ct: Uint8Array = raw.subarray(16);
  const keyGen: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
  const symKey: cryptoFramework.SymKey = await keyGen.convertKey({ data: hexToBytes(PUSH_KEY_HEX) });
  const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|CBC|PKCS7');
  const ivBlob: cryptoFramework.DataBlob = { data: iv };
  const ivParams: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: ivBlob };
  await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, ivParams);
  const up: cryptoFramework.DataBlob | null = await cipher.update({ data: ct });
  const fin: cryptoFramework.DataBlob | null = await cipher.doFinal(null);
  hilog.info(DOMAIN, TAG, 'ctLen=%{public}d upLen=%{public}d finLen=%{public}d',
    ct.length, up === null ? -1 : up.data.length, fin === null ? -1 : fin.data.length);
  const all: Uint8Array = concat(up === null ? undefined : up.data, fin === null ? undefined : fin.data);
  // doFinal() may hand back null for CBC; update() already carries the full
  // plaintext including PKCS7 padding. Strip the padding ourselves so
  // JSON.parse never sees 0x01..0x10 tail bytes (0x01 is not JSON space).
  let len: number = all.length;
  if (len > 0) {
    const pad: number = all[len - 1];
    if (pad > 0 && pad <= 16 && pad <= len) {
      len -= pad;
    }
  }
  const text: string = new util.TextDecoder('utf-8').decodeToString(all.subarray(0, len));
  return JSON.parse(text) as PushMsg;
}