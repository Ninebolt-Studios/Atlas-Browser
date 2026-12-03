using System;
using System.Collections.Generic;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace Atlas
{
    /// End-to-end encrypted saves, byte-for-byte the same as Atlas on iPhone, iPad, Android and the web:
    /// vault id = SHA-256("atlas-vault:" + secret), key = PBKDF2-SHA256(secret, "atlas-sync-v1", 150000),
    /// data = base64url(iv[12] + AES-256-GCM ciphertext + tag[16]).
    /// AES-GCM uses Windows' own crypto library (CNG), so nothing extra ships with the app.
    static class Vault
    {
        public const string Server = "https://atlas-sync.browser-atlas.workers.dev";
        public static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 64 };
        static readonly HttpClient Http = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };

        public sealed class Key { public string Code; public string Id; public byte[] Bytes; }

        public static string Secret(string name, string pass) => "u:" + (name ?? "").Trim().ToLowerInvariant() + "\n" + pass;

        static string NCode(string c)
        {
            var sb = new StringBuilder();
            foreach (var ch in (c ?? "").ToUpperInvariant()) if ((ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9')) sb.Append(ch);
            return sb.ToString();
        }
        public static bool LooksLikeCode(string c) => NCode(c).Length >= 16;
        static string Sec(string c) => c.StartsWith("u:") ? c : NCode(c);

        static readonly Dictionary<string, Key> cache = new Dictionary<string, Key>();
        public static Key For(string code)
        {
            lock (cache) if (cache.TryGetValue(code, out var hit)) return hit;
            var c = Sec(code);
            var utf8 = new UTF8Encoding(false);
            string id;
            using (var sha = SHA256.Create())
            {
                var h = sha.ComputeHash(utf8.GetBytes("atlas-vault:" + c));
                var sb = new StringBuilder(64);
                foreach (var b in h) sb.Append(b.ToString("x2"));
                id = sb.ToString();
            }
            byte[] k;
            using (var kdf = new Rfc2898DeriveBytes(utf8.GetBytes(c), utf8.GetBytes("atlas-sync-v1"), 150000, HashAlgorithmName.SHA256))
                k = kdf.GetBytes(32);
            var key = new Key { Code = code, Id = id, Bytes = k };
            lock (cache) cache[code] = key;
            return key;
        }

        public static string Seal(object data, Key k)
        {
            var iv = new byte[12];
            using (var rng = RandomNumberGenerator.Create()) rng.GetBytes(iv);
            return SealWith(Encoding.UTF8.GetBytes(Json.Serialize(data)), k, iv);
        }

        static string SealWith(byte[] plain, Key k, byte[] iv)
        {
            var tag = new byte[16];
            var ct = Gcm(true, k.Bytes, iv, plain, tag);
            var all = new byte[12 + ct.Length + 16];
            Buffer.BlockCopy(iv, 0, all, 0, 12);
            Buffer.BlockCopy(ct, 0, all, 12, ct.Length);
            Buffer.BlockCopy(tag, 0, all, 12 + ct.Length, 16);
            return Convert.ToBase64String(all).Replace('+', '-').Replace('/', '_').TrimEnd('=');
        }

        public static Dictionary<string, object> Unseal(string data, Key k)
        {
            var text = Encoding.UTF8.GetString(Open(data, k));
            return Json.DeserializeObject(text) as Dictionary<string, object>;
        }

        static byte[] Open(string data, Key k)
        {
            var t = data.Replace('-', '+').Replace('_', '/');
            t += new string('=', (4 - t.Length % 4) % 4);
            var all = Convert.FromBase64String(t);
            if (all.Length < 28) throw new CryptographicException("short");
            var iv = new byte[12]; var tag = new byte[16]; var ct = new byte[all.Length - 28];
            Buffer.BlockCopy(all, 0, iv, 0, 12);
            Buffer.BlockCopy(all, 12, ct, 0, ct.Length);
            Buffer.BlockCopy(all, 12 + ct.Length, tag, 0, 16);
            return Gcm(false, k.Bytes, iv, ct, tag);
        }

        // ---- Save server ----
        public sealed class Reply { public int Status; public Dictionary<string, object> Body; }

        public static async Task<Reply> Get(string id) => await Send(HttpMethod.Get, id, null);
        public static async Task<Reply> Put(string id, string data, long updated) =>
            await Send(HttpMethod.Put, id, Json.Serialize(new Dictionary<string, object> { ["data"] = data, ["updated"] = updated }));

        static async Task<Reply> Send(HttpMethod method, string id, string body)
        {
            try
            {
                var req = new HttpRequestMessage(method, Server + "/v1/vault/" + id);
                req.Headers.CacheControl = new System.Net.Http.Headers.CacheControlHeaderValue { NoStore = true };
                if (body != null) req.Content = new StringContent(body, Encoding.UTF8, "application/json");
                using (var res = await Http.SendAsync(req).ConfigureAwait(false))
                {
                    var text = await res.Content.ReadAsStringAsync().ConfigureAwait(false);
                    Dictionary<string, object> json = null;
                    try { json = Json.DeserializeObject(text) as Dictionary<string, object>; } catch { }
                    return new Reply { Status = (int)res.StatusCode, Body = json };
                }
            }
            catch { return new Reply { Status = 0 }; }
        }

        /// Checks the crypto against a vector made by an independent implementation.
        public static string SelfTest()
        {
            var k = For(Secret(" Tester ", "hunter22"));
            if (k.Id != "2822ebf3d5165da85d712a1fe72d726407c165bad82390491c1502380bef2cab") return "vault id";
            var plain = Encoding.UTF8.GetString(Open("AAECAwQFBgcICQoLRTaGCCDyNTw3aALlBoBzEGF_9AFZcEC3vIz2380rGz_RvVZnBw", k));
            if (plain != "{\"app\":\"atlas\",\"v\":1}") return "decrypt";
            var iv = new byte[12]; for (int i = 0; i < 12; i++) iv[i] = (byte)i;
            if (SealWith(Encoding.UTF8.GetBytes(plain), k, iv) != "AAECAwQFBgcICQoLRTaGCCDyNTw3aALlBoBzEGF_9AFZcEC3vIz2380rGz_RvVZnBw") return "encrypt";
            var round = Unseal(Seal(new Dictionary<string, object> { ["x"] = "h\u00e9llo" }, k), k);
            if ((string)round["x"] != "h\u00e9llo") return "round trip";
            try { Open("AAECAwQFBgcICQoLSTaGCCDyNTw3aALlBoBzEGF_9AFZcEC3vIz2380rGz_RvVZnBw", k); return "tamper"; } catch (CryptographicException) { }
            return null;
        }

        // ---- AES-GCM through Windows CNG (bcrypt.dll) ----
        [StructLayout(LayoutKind.Sequential)]
        struct AuthInfo
        {
            public int cbSize, dwInfoVersion;
            public IntPtr pbNonce; public int cbNonce;
            public IntPtr pbAuthData; public int cbAuthData;
            public IntPtr pbTag; public int cbTag;
            public IntPtr pbMacContext; public int cbMacContext;
            public int cbAAD; public long cbData; public int dwFlags;
        }
        [DllImport("bcrypt.dll", CharSet = CharSet.Unicode)] static extern int BCryptOpenAlgorithmProvider(out IntPtr alg, string id, string impl, int flags);
        [DllImport("bcrypt.dll", CharSet = CharSet.Unicode)] static extern int BCryptSetProperty(IntPtr obj, string prop, byte[] input, int size, int flags);
        [DllImport("bcrypt.dll")] static extern int BCryptGenerateSymmetricKey(IntPtr alg, out IntPtr key, IntPtr obj, int objSize, byte[] secret, int secretSize, int flags);
        [DllImport("bcrypt.dll")] static extern int BCryptEncrypt(IntPtr key, byte[] input, int inSize, ref AuthInfo info, byte[] iv, int ivSize, byte[] output, int outSize, out int result, int flags);
        [DllImport("bcrypt.dll")] static extern int BCryptDecrypt(IntPtr key, byte[] input, int inSize, ref AuthInfo info, byte[] iv, int ivSize, byte[] output, int outSize, out int result, int flags);
        [DllImport("bcrypt.dll")] static extern int BCryptDestroyKey(IntPtr key);
        [DllImport("bcrypt.dll")] static extern int BCryptCloseAlgorithmProvider(IntPtr alg, int flags);

        static byte[] Gcm(bool encrypt, byte[] key, byte[] iv, byte[] input, byte[] tag)
        {
            Check(BCryptOpenAlgorithmProvider(out var alg, "AES", null, 0));
            var hKey = IntPtr.Zero;
            var hIv = GCHandle.Alloc(iv, GCHandleType.Pinned);
            var hTag = GCHandle.Alloc(tag, GCHandleType.Pinned);
            try
            {
                var mode = Encoding.Unicode.GetBytes("ChainingModeGCM\0");
                Check(BCryptSetProperty(alg, "ChainingMode", mode, mode.Length, 0));
                Check(BCryptGenerateSymmetricKey(alg, out hKey, IntPtr.Zero, 0, key, key.Length, 0));
                var info = new AuthInfo
                {
                    cbSize = Marshal.SizeOf(typeof(AuthInfo)), dwInfoVersion = 1,
                    pbNonce = hIv.AddrOfPinnedObject(), cbNonce = iv.Length,
                    pbTag = hTag.AddrOfPinnedObject(), cbTag = tag.Length
                };
                var output = new byte[input.Length];
                int n;
                var status = encrypt
                    ? BCryptEncrypt(hKey, input, input.Length, ref info, null, 0, output, output.Length, out n, 0)
                    : BCryptDecrypt(hKey, input, input.Length, ref info, null, 0, output, output.Length, out n, 0);
                Check(status);
                return output;
            }
            finally
            {
                hIv.Free(); hTag.Free();
                if (hKey != IntPtr.Zero) BCryptDestroyKey(hKey);
                BCryptCloseAlgorithmProvider(alg, 0);
            }
        }

        static void Check(int status) { if (status != 0) throw new CryptographicException("CNG error 0x" + status.ToString("X8")); }
    }
}
