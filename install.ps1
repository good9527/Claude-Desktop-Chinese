param(
    [Parameter(Mandatory=$false)][Alias("i")][switch]$Install,
    [Parameter(Mandatory=$false)][Alias("u")][switch]$Uninstall,
    [Parameter(Mandatory=$false)][Alias("c")][switch]$Check,
    [Parameter(Mandatory=$false)][Alias("doc","diag")][switch]$Doctor,
    [Parameter(Mandatory=$false)][Alias("r")][switch]$Restore,
    [Parameter(Mandatory=$false)][ValidateSet("enable", "disable", "status", "")][string]$Daemon = "",
    [Parameter(Mandatory=$false)][switch]$DaemonOn,
    [Parameter(Mandatory=$false)][switch]$DaemonOff,
    [Parameter(Mandatory=$false)][switch]$NoDaemon,
    [Parameter(Mandatory=$false)][Alias("q")][switch]$Quiet,
    [Parameter(Mandatory=$false)][switch]$Silent,
    [Parameter(Mandatory=$false)][switch]$Offline,
    [Parameter(Mandatory=$false)][switch]$Restart,
    [Parameter(Mandatory=$false)][switch]$Log,
    [Parameter(Mandatory=$false)][Alias("p")][string]$Path,
    [Parameter(Mandatory=$false)][switch]$Json
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = "Stop"

if ($Silent) { $Quiet = $true }

$repoOwner = "good9527"
$repoName = "Claude-Desktop-Chinese"
$cacheDir = Join-Path $env:LOCALAPPDATA "Claude-Chinese-Patch"
$cachedDict = Join-Path $cacheDir "zh-CN.json"
$backupFile = Join-Path $cacheDir "en-US-original.json"
$dynamicBackupFile = Join-Path $cacheDir "en-US-dynamic-original.json"
$watcherDst = Join-Path $cacheDir "watcher.ps1"
$regRunKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$regRunName = "ClaudeDesktopChineseAutoHeal"
$taskName = "ClaudeDesktopChineseWatcher"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$asarEngineCode = @'
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Globalization;
using System.Security.Cryptography;

public class ClaudeAsarEngine {
    public class SimpleJson {
        public static object Parse(string json) {
            int idx = 0;
            return ParseValue(json, ref idx);
        }

        private static void SkipWhite(string s, ref int idx) {
            while (idx < s.Length && char.IsWhiteSpace(s[idx])) idx++;
        }

        private static object ParseValue(string s, ref int idx) {
            SkipWhite(s, ref idx);
            if (idx >= s.Length) return null;
            char c = s[idx];
            if (c == '{') return ParseObject(s, ref idx);
            if (c == '[') return ParseArray(s, ref idx);
            if (c == '"') return ParseString(s, ref idx);
            if (char.IsDigit(c) || c == '-') return ParseNumber(s, ref idx);
            if (idx + 4 <= s.Length && string.Compare(s, idx, "true", 0, 4, StringComparison.Ordinal) == 0) { idx += 4; return true; }
            if (idx + 5 <= s.Length && string.Compare(s, idx, "false", 0, 5, StringComparison.Ordinal) == 0) { idx += 5; return false; }
            if (idx + 4 <= s.Length && string.Compare(s, idx, "null", 0, 4, StringComparison.Ordinal) == 0) { idx += 4; return null; }
            throw new Exception("Unexpected JSON token at " + idx);
        }

        private static Dictionary<string, object> ParseObject(string s, ref int idx) {
            var dict = new Dictionary<string, object>(StringComparer.Ordinal);
            idx++;
            while (true) {
                SkipWhite(s, ref idx);
                if (idx >= s.Length) break;
                if (s[idx] == '}') { idx++; break; }
                string key = ParseString(s, ref idx);
                SkipWhite(s, ref idx);
                if (idx < s.Length && s[idx] == ':') idx++;
                object val = ParseValue(s, ref idx);
                dict[key] = val;
                SkipWhite(s, ref idx);
                if (idx < s.Length && s[idx] == ',') idx++;
                else if (idx < s.Length && s[idx] == '}') { idx++; break; }
                else if (idx < s.Length) throw new Exception("Expected ',' or '}' at " + idx);
            }
            return dict;
        }

        private static List<object> ParseArray(string s, ref int idx) {
            var list = new List<object>();
            idx++;
            while (true) {
                SkipWhite(s, ref idx);
                if (idx >= s.Length) break;
                if (s[idx] == ']') { idx++; break; }
                list.Add(ParseValue(s, ref idx));
                SkipWhite(s, ref idx);
                if (idx < s.Length && s[idx] == ',') idx++;
                else if (idx < s.Length && s[idx] == ']') { idx++; break; }
                else if (idx < s.Length) throw new Exception("Expected ',' or ']' at " + idx);
            }
            return list;
        }

        private static string ParseString(string s, ref int idx) {
            SkipWhite(s, ref idx);
            if (idx >= s.Length || s[idx] != '"') throw new Exception("Expected '\"' at " + idx);
            idx++;
            var sb = new StringBuilder();
            while (idx < s.Length) {
                char c = s[idx++];
                if (c == '"') break;
                if (c == '\\' && idx < s.Length) {
                    char esc = s[idx++];
                    if (esc == '"') sb.Append('"');
                    else if (esc == '\\') sb.Append('\\');
                    else if (esc == '/') sb.Append('/');
                    else if (esc == 'b') sb.Append('\b');
                    else if (esc == 'f') sb.Append('\f');
                    else if (esc == 'n') sb.Append('\n');
                    else if (esc == 'r') sb.Append('\r');
                    else if (esc == 't') sb.Append('\t');
                    else if (esc == 'u' && idx + 4 <= s.Length) {
                        sb.Append((char)Convert.ToInt32(s.Substring(idx, 4), 16));
                        idx += 4;
                    } else {
                        sb.Append(esc);
                    }
                } else {
                    sb.Append(c);
                }
            }
            return sb.ToString();
        }

        private static object ParseNumber(string s, ref int idx) {
            int start = idx;
            if (s[idx] == '-') idx++;
            bool isFloat = false;
            while (idx < s.Length) {
                char ch = s[idx];
                if (char.IsDigit(ch)) { idx++; continue; }
                if (ch == '.' || ch == 'e' || ch == 'E' || ch == '+' || ch == '-') {
                    isFloat = true;
                    idx++;
                    continue;
                }
                break;
            }
            string num = s.Substring(start, idx - start);
            long lv;
            if (!isFloat && long.TryParse(num, NumberStyles.Integer, CultureInfo.InvariantCulture, out lv)) {
                return lv;
            }
            return double.Parse(num, CultureInfo.InvariantCulture);
        }

        public static string Serialize(object obj) {
            var sb = new StringBuilder();
            SerializeValue(obj, sb);
            return sb.ToString();
        }

        private static void SerializeValue(object obj, StringBuilder sb) {
            if (obj == null) { sb.Append("null"); return; }
            if (obj is string) {
                sb.Append('"');
                foreach (char c in (string)obj) {
                    if (c == '"') sb.Append("\\\"");
                    else if (c == '\\') sb.Append("\\\\");
                    else if (c == '\b') sb.Append("\\b");
                    else if (c == '\f') sb.Append("\\f");
                    else if (c == '\n') sb.Append("\\n");
                    else if (c == '\r') sb.Append("\\r");
                    else if (c == '\t') sb.Append("\\t");
                    else if ((int)c < 32) sb.AppendFormat("\\u{0:x4}", (int)c);
                    else sb.Append(c);
                }
                sb.Append('"');
            } else if (obj is bool) {
                sb.Append((bool)obj ? "true" : "false");
            } else if (obj is long || obj is int || obj is uint || obj is ulong) {
                sb.Append(Convert.ToString(obj, CultureInfo.InvariantCulture));
            } else if (obj is double || obj is float) {
                sb.Append(Convert.ToString(obj, CultureInfo.InvariantCulture));
            } else if (obj is Dictionary<string, object>) {
                sb.Append('{');
                bool first = true;
                foreach (var kvp in (Dictionary<string, object>)obj) {
                    if (!first) sb.Append(',');
                    first = false;
                    SerializeValue(kvp.Key, sb);
                    sb.Append(':');
                    SerializeValue(kvp.Value, sb);
                }
                sb.Append('}');
            } else if (obj is List<object>) {
                sb.Append('[');
                bool first = true;
                foreach (var item in (List<object>)obj) {
                    if (!first) sb.Append(',');
                    first = false;
                    SerializeValue(item, sb);
                }
                sb.Append(']');
            } else {
                SerializeValue(Convert.ToString(obj, CultureInfo.InvariantCulture), sb);
            }
        }
    }

    public class AsarEntry {
        public string EntryPath;
        public long DataStart;
        public long Offset;
        public long Size;
        public bool IsUnpacked;
        public Dictionary<string, object> RootHeader;
        public Dictionary<string, object> EntryNode;
    }

    private static long ToLong(object val) {
        if (val is long) return (long)val;
        if (val is int) return (int)val;
        if (val is double) return (long)(double)val;
        if (val is string) return long.Parse((string)val, CultureInfo.InvariantCulture);
        return Convert.ToInt64(val, CultureInfo.InvariantCulture);
    }

    private static uint ReadUInt32LE(Stream s) {
        byte[] b = new byte[4];
        int total = 0;
        while (total < 4) {
            int n = s.Read(b, total, 4 - total);
            if (n <= 0) throw new EndOfStreamException("Unexpected EOF reading ASAR header");
            total += n;
        }
        if (!BitConverter.IsLittleEndian) Array.Reverse(b);
        return BitConverter.ToUInt32(b, 0);
    }

    private static void WriteUInt32LE(Stream s, uint val) {
        byte[] b = BitConverter.GetBytes(val);
        if (!BitConverter.IsLittleEndian) Array.Reverse(b);
        s.Write(b, 0, 4);
    }

    public static AsarEntry FindEntry(string asarPath, string entryPath) {
        if (string.IsNullOrEmpty(asarPath) || string.IsNullOrEmpty(entryPath) || !File.Exists(asarPath)) return null;
        string normalized = entryPath.Replace('\\', '/').Trim('/');
        string[] parts = normalized.Split(new char[] { '/' }, StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length == 0) return null;

        using (var fs = new FileStream(asarPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
            uint sizeFlag = ReadUInt32LE(fs);
            uint headerBufSize = ReadUInt32LE(fs);
            uint headerSize = ReadUInt32LE(fs);
            uint headerJsonLen = ReadUInt32LE(fs);
            if (sizeFlag != 4 || headerJsonLen > 128 * 1024 * 1024) {
                throw new InvalidDataException("Invalid ASAR Pickle header in " + asarPath);
            }
            byte[] headerBytes = new byte[headerJsonLen];
            int total = 0;
            while (total < headerBytes.Length) {
                int n = fs.Read(headerBytes, total, headerBytes.Length - total);
                if (n <= 0) throw new EndOfStreamException("Truncated ASAR JSON header");
                total += n;
            }
            long dataStart = 8L + (long)headerBufSize;
            string jsonStr = Encoding.UTF8.GetString(headerBytes);
            var root = SimpleJson.Parse(jsonStr) as Dictionary<string, object>;
            if (root == null) return null;

            Dictionary<string, object> curr = root;
            for (int i = 0; i < parts.Length; i++) {
                object filesObj;
                if (!curr.TryGetValue("files", out filesObj)) return null;
                var filesDict = filesObj as Dictionary<string, object>;
                if (filesDict == null) return null;
                object nextObj;
                if (!filesDict.TryGetValue(parts[i], out nextObj)) return null;
                var nextDict = nextObj as Dictionary<string, object>;
                if (nextDict == null) return null;
                if (i == parts.Length - 1) {
                    if (!nextDict.ContainsKey("size")) return null;
                    bool unpacked = nextDict.ContainsKey("unpacked") && (nextDict["unpacked"] is bool) && (bool)nextDict["unpacked"];
                    long off = nextDict.ContainsKey("offset") ? ToLong(nextDict["offset"]) : 0L;
                    long sz = ToLong(nextDict["size"]);
                    return new AsarEntry {
                        EntryPath = normalized,
                        DataStart = dataStart,
                        Offset = off,
                        Size = sz,
                        IsUnpacked = unpacked,
                        RootHeader = root,
                        EntryNode = nextDict
                    };
                }
                curr = nextDict;
            }
        }
        return null;
    }

    public static bool HasEntry(string asarPath, string entryPath) {
        try {
            var e = FindEntry(asarPath, entryPath);
            return (e != null && !e.IsUnpacked);
        } catch {
            return false;
        }
    }

    public static byte[] ReadEntryBytes(string asarPath, string entryPath) {
        var entry = FindEntry(asarPath, entryPath);
        if (entry == null) throw new FileNotFoundException("Entry not found in ASAR: " + entryPath);
        if (entry.IsUnpacked) throw new InvalidOperationException("ASAR entry is unpacked: " + entryPath);
        if (entry.Size > int.MaxValue) throw new InvalidOperationException("ASAR entry too large");

        byte[] buf = new byte[(int)entry.Size];
        using (var fs = new FileStream(asarPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
            fs.Seek(entry.DataStart + entry.Offset, SeekOrigin.Begin);
            int total = 0;
            while (total < buf.Length) {
                int n = fs.Read(buf, total, buf.Length - total);
                if (n <= 0) throw new EndOfStreamException("Unexpected EOF reading ASAR entry: " + entryPath);
                total += n;
            }
        }
        return buf;
    }

    public static string ReadEntryUtf8(string asarPath, string entryPath) {
        byte[] raw = ReadEntryBytes(asarPath, entryPath);
        return Encoding.UTF8.GetString(raw);
    }

    private static string Sha256Hex(byte[] data, int offset, int count) {
        using (var sha = SHA256.Create()) {
            byte[] h = sha.ComputeHash(data, offset, count);
            return BitConverter.ToString(h).Replace("-", "").ToLowerInvariant();
        }
    }

    private static void UpdateIntegrityNode(Dictionary<string, object> node, byte[] data) {
        object intObj;
        if (!node.TryGetValue("integrity", out intObj)) return;
        var integrity = intObj as Dictionary<string, object>;
        if (integrity == null) return;
        long blockSize = integrity.ContainsKey("blockSize") ? ToLong(integrity["blockSize"]) : 4194304L;
        if (blockSize <= 0) blockSize = 4194304L;
        integrity["algorithm"] = "SHA256";
        integrity["hash"] = Sha256Hex(data, 0, data.Length);
        var blocks = new List<object>();
        if (data.Length == 0) {
            blocks.Add(Sha256Hex(data, 0, 0));
        } else {
            int pos = 0;
            int bs = (int)Math.Min(blockSize, (long)int.MaxValue);
            while (pos < data.Length) {
                int len = Math.Min(bs, data.Length - pos);
                blocks.Add(Sha256Hex(data, pos, len));
                pos += len;
            }
        }
        integrity["blocks"] = blocks;
    }

    public static string WriteEntryBytes(string asarPath, string entryPath, byte[] newBytes) {
        var entry = FindEntry(asarPath, entryPath);
        if (entry == null) throw new FileNotFoundException("Entry not found in ASAR: " + entryPath);
        if (entry.IsUnpacked) throw new InvalidOperationException("ASAR entry is unpacked: " + entryPath);

        if ((long)newBytes.Length <= entry.Size) {
            byte[] padded = new byte[(int)entry.Size];
            Buffer.BlockCopy(newBytes, 0, padded, 0, newBytes.Length);
            for (int i = newBytes.Length; i < padded.Length; i++) {
                padded[i] = 0x20;
            }
            using (var fs = new FileStream(asarPath, FileMode.Open, FileAccess.ReadWrite, FileShare.ReadWrite)) {
                fs.Seek(entry.DataStart + entry.Offset, SeekOrigin.Begin);
                fs.Write(padded, 0, padded.Length);
                fs.Flush(true);
            }
            return "in-place";
        }

        long oldFileLen = new FileInfo(asarPath).Length;
        long oldPayloadLen = Math.Max(0L, oldFileLen - entry.DataStart);
        entry.EntryNode["offset"] = oldPayloadLen.ToString(CultureInfo.InvariantCulture);
        entry.EntryNode["size"] = (long)newBytes.Length;
        UpdateIntegrityNode(entry.EntryNode, newBytes);

        string newHeaderJson = SimpleJson.Serialize(entry.RootHeader);
        byte[] jsonBytes = Encoding.UTF8.GetBytes(newHeaderJson);
        int alignedJsonLen = ((jsonBytes.Length + 3) / 4) * 4;
        int padLen = alignedJsonLen - jsonBytes.Length;
        uint headerSize = (uint)(alignedJsonLen + 4);
        uint headerBufSize = headerSize + 4;

        string tmpPath = Path.Combine(Path.GetTempPath(), "claude-asar-" + Guid.NewGuid().ToString("N") + ".tmp");
        try {
            using (var src = new FileStream(asarPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var dst = new FileStream(tmpPath, FileMode.Create, FileAccess.Write, FileShare.None)) {
                WriteUInt32LE(dst, 4);
                WriteUInt32LE(dst, headerBufSize);
                WriteUInt32LE(dst, headerSize);
                WriteUInt32LE(dst, (uint)jsonBytes.Length);
                dst.Write(jsonBytes, 0, jsonBytes.Length);
                for (int i = 0; i < padLen; i++) dst.WriteByte(0);

                src.Seek(entry.DataStart, SeekOrigin.Begin);
                byte[] copyBuf = new byte[1024 * 1024];
                long remaining = oldPayloadLen;
                while (remaining > 0) {
                    int chunk = (int)Math.Min(copyBuf.Length, remaining);
                    int n = src.Read(copyBuf, 0, chunk);
                    if (n <= 0) break;
                    dst.Write(copyBuf, 0, n);
                    remaining -= n;
                }
                dst.Write(newBytes, 0, newBytes.Length);
                dst.Flush(true);
            }

            using (var srcTmp = new FileStream(tmpPath, FileMode.Open, FileAccess.Read, FileShare.Read))
            using (var targetStream = new FileStream(asarPath, FileMode.Create, FileAccess.ReadWrite, FileShare.None)) {
                srcTmp.CopyTo(targetStream, 1024 * 1024);
                targetStream.Flush(true);
            }
        } finally {
            if (File.Exists(tmpPath)) {
                try { File.Delete(tmpPath); } catch {}
            }
        }
        return "repack";
    }
}
'@

if (-not ([System.Management.Automation.PSTypeName]'ClaudeAsarEngine').Type) {
    Add-Type -TypeDefinition $asarEngineCode -Language CSharp
}

function Write-Msg {
    param([string]$Message, [string]$Color = "Gray")
    if (-not $Quiet) {
        Write-Host $Message -ForegroundColor $Color
    }
}

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-CjkCount {
    param([string]$Text)
    if (-not $Text) { return 0 }
    return ([regex]::Matches($Text, "[\u4e00-\u9fff]")).Count
}

function Test-FileWritable {
    param([string]$FilePath)
    if (-not $FilePath -or -not (Test-Path -LiteralPath $FilePath)) { return $false }
    try {
        $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
        $fs.Close()
        return $true
    } catch {
        return $false
    }
}

function Read-JsonDictionaryFromText {
    param([Parameter(Mandatory=$true)][string]$Text)
    $dict = New-Object System.Collections.Specialized.OrderedDictionary ([System.StringComparer]::Ordinal)

    if ($PSVersionTable.PSVersion.Major -lt 6) {
        Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
        $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $ser.MaxJsonLength = [int]::MaxValue
        $raw = $ser.DeserializeObject($Text)
        if ($raw -is [System.Collections.IDictionary]) {
            foreach ($entry in $raw.GetEnumerator()) {
                $val = if ($null -ne $entry.Value) { [string]$entry.Value } else { "" }
                $dict[[string]$entry.Key] = $val
            }
        }
    } else {
        $doc = [System.Text.Json.JsonDocument]::Parse($Text)
        try {
            foreach ($prop in $doc.RootElement.EnumerateObject()) {
                $val = if ($prop.Value.ValueKind -eq [System.Text.Json.JsonValueKind]::String) {
                    $prop.Value.GetString()
                } else {
                    $prop.Value.ToString()
                }
                $dict[$prop.Name] = $val
            }
        } finally {
            $doc.Dispose()
        }
    }
    return $dict
}

function Read-JsonDictionary {
    param([Parameter(Mandatory=$true)][string]$FilePath)
    $text = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
    return (Read-JsonDictionaryFromText -Text $text)
}

function Append-JsonEscapedString {
    param(
        [System.Text.StringBuilder]$Sb,
        [string]$Value
    )
    [void]$Sb.Append('"')
    if ($null -ne $Value) {
        for ($idx = 0; $idx -lt $Value.Length; $idx++) {
            $ch = $Value[$idx]
            $code = [int][char]$ch
            switch ($code) {
                34 { [void]$Sb.Append('\"') }
                92 { [void]$Sb.Append('\\') }
                8  { [void]$Sb.Append('\b') }
                12 { [void]$Sb.Append('\f') }
                10 { [void]$Sb.Append('\n') }
                13 { [void]$Sb.Append('\r') }
                9  { [void]$Sb.Append('\t') }
                default {
                    if ($code -lt 32) {
                        [void]$Sb.AppendFormat('\u{0:x4}', $code)
                    } else {
                        [void]$Sb.Append($ch)
                    }
                }
            }
        }
    }
    [void]$Sb.Append('"')
}

function ConvertTo-CompactJsonBytes {
    param([Parameter(Mandatory=$true)]$Dict)
    $sb = New-Object System.Text.StringBuilder (1024 * 64)
    [void]$sb.Append('{')
    $first = $true
    foreach ($entry in $Dict.GetEnumerator()) {
        if (-not $first) { [void]$sb.Append(',') }
        $first = $false
        Append-JsonEscapedString -Sb $sb -Value ([string]$entry.Key)
        [void]$sb.Append(':')
        Append-JsonEscapedString -Sb $sb -Value ([string]$entry.Value)
    }
    [void]$sb.Append('}')
    return $utf8NoBom.GetBytes($sb.ToString())
}

function Write-JsonDictionary {
    param(
        [Parameter(Mandatory=$true)]$Dict,
        [Parameter(Mandatory=$true)][string]$FilePath
    )
    $bytes = ConvertTo-CompactJsonBytes -Dict $Dict
    [System.IO.File]::WriteAllBytes($FilePath, $bytes)
}

function Get-CdnFile {
    param([string]$RelPath, [string]$Dest)
    $mirrors = @(
        "https://fastly.jsdelivr.net/gh/$repoOwner/$repoName@main/$RelPath",
        "https://cdn.jsdelivr.net/gh/$repoOwner/$repoName@main/$RelPath",
        "https://ghfast.top/https://raw.githubusercontent.com/$repoOwner/$repoName/main/$RelPath",
        "https://raw.githubusercontent.com/$repoOwner/$repoName/main/$RelPath"
    )
    $destDir = Split-Path $Dest -Parent
    if ($destDir -and -not (Test-Path -LiteralPath $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    $tmp = "$Dest.tmp.$([Guid]::NewGuid().ToString('N'))"
    foreach ($url in $mirrors) {
        try {
            $wc = New-Object System.Net.WebClient
            $wc.Encoding = [System.Text.Encoding]::UTF8
            $wc.Headers.Add("User-Agent", "ClaudeChineseInstaller/2.2")
            $wc.DownloadFile($url, $tmp)
            if ((Test-Path -LiteralPath $tmp) -and ((Get-Item -LiteralPath $tmp).Length -gt 100)) {
                Move-Item -LiteralPath $tmp -Destination $Dest -Force
                return $true
            }
        } catch {}
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
    return $false
}

function Get-FileSha256 {
    param([Parameter(Mandatory=$true)][string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath)) { return $null }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $fs = [System.IO.File]::OpenRead($FilePath)
        try {
            $hash = $sha.ComputeHash($fs)
            return ([BitConverter]::ToString($hash)).Replace("-", "").ToLowerInvariant()
        } finally {
            $fs.Close()
        }
    } finally {
        $sha.Dispose()
    }
}

function Build-ForwardedArgs {
    $parts = New-Object System.Collections.Generic.List[string]
    if ($Install)   { $parts.Add("-Install") }
    if ($Uninstall) { $parts.Add("-Uninstall") }
    if ($Restore)   { $parts.Add("-Restore") }
    if ($Check)     { $parts.Add("-Check") }
    if ($Doctor)    { $parts.Add("-Doctor") }
    if ($DaemonOn)  { $parts.Add("-DaemonOn") }
    if ($DaemonOff) { $parts.Add("-DaemonOff") }
    if ($NoDaemon)  { $parts.Add("-NoDaemon") }
    if ($Daemon)    { $parts.Add("-Daemon `"$Daemon`"") }
    if ($Quiet)     { $parts.Add("-Quiet") }
    if ($Offline)   { $parts.Add("-Offline") }
    if ($Restart)   { $parts.Add("-Restart") }
    if ($Json)      { $parts.Add("-Json") }
    if ($Path)      { $parts.Add("-Path `"$($Path.Replace('"', '\"'))`"") }
    return ($parts -join " ")
}

function Start-ElevatedSelf {
    if (Test-IsAdmin) { return }
    Write-Msg "正在申请管理员权限以接管 Windows 商店受保护目录..." "Yellow"
    Write-Msg "（系统将自动弹出用户账户控制 UAC 提示窗口，请点击【是】继续）" "Cyan"

    $tempDownloaded = $false
    $script = if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) {
        $PSCommandPath
    } else {
        $temp = Join-Path $env:TEMP "claude_install_elevated.ps1"
        if (-not (Get-CdnFile -RelPath "install.ps1" -Dest $temp)) {
            Write-Msg "无法下载提权安装脚本，请检查网络连接或手动以管理员身份运行。" "Red"
            exit 1
        }
        $tempDownloaded = $true
        $temp
    }

    $fwd = Build-ForwardedArgs
    $cmdBody = "& '$script' $fwd; `$ec = `$LASTEXITCODE; if (`$ec -eq `$null) { `$ec = 0 }; exit `$ec"
    $psArgs = "-NoProfile -ExecutionPolicy Bypass -Command `"$cmdBody`""

    try {
        $p = Start-Process powershell.exe -ArgumentList $psArgs -Verb RunAs -PassThru
        $p.WaitForExit()
        if ($tempDownloaded) {
            Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
        }
        if ($p.ExitCode -eq 0) {
            Write-Msg "[+] 管理员权限执行完成！" "Green"
        }
        exit $p.ExitCode
    } catch {
        if ($tempDownloaded) {
            Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
        }
        Write-Msg "用户取消了授权或系统策略限制提权: $($_.Exception.Message)" "Yellow"
        exit 1
    }
}

function Find-ClaudeI18nFile {
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        if ($Path -like "*en-US.json") { return $Path }
        if ($Path -like "*.asar") { return $null }
        $candidate = Join-Path $Path "app\resources\ion-dist\i18n\en-US.json"
        if (Test-Path -LiteralPath $candidate) { return $candidate }
        $found = Get-ChildItem -LiteralPath $Path -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return $found.FullName }
        return $null
    }

    $appx = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($appx -and $appx.InstallLocation) {
        $candidate = Join-Path $appx.InstallLocation "app\resources\ion-dist\i18n\en-US.json"
        if (Test-Path -LiteralPath $candidate) { return $candidate }

        $found = Get-ChildItem -LiteralPath $appx.InstallLocation -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return $found.FullName }
    }

    $exeCandidates = @(
        "$env:LOCALAPPDATA\AnthropicClaude",
        "$env:LOCALAPPDATA\Programs\Claude",
        "$env:ProgramFiles\Claude",
        "${env:ProgramFiles(x86)}\Claude"
    )
    foreach ($dir in $exeCandidates) {
        if (Test-Path -LiteralPath $dir) {
            $found = Get-ChildItem -LiteralPath $dir -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    return $null
}

function Find-ClaudeAsarArchive {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        if ((Get-Item -LiteralPath $Path) -is [System.IO.FileInfo]) {
            if ($Path -like "*.asar") { return $Path }
            return $null
        }
        foreach ($rel in @("app\resources\ion-dist.asar", "resources\ion-dist.asar", "ion-dist.asar")) {
            $cand = Join-Path $Path $rel
            if (Test-Path -LiteralPath $cand) { $candidates.Add($cand) }
        }
        $hit = Get-ChildItem -LiteralPath $Path -Filter "ion-dist.asar" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { $candidates.Add($hit.FullName) }
    } else {
        $roots = New-Object System.Collections.Generic.List[string]
        $appx = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
        if ($appx -and $appx.InstallLocation) { $roots.Add($appx.InstallLocation) }
        foreach ($dir in @("$env:LOCALAPPDATA\AnthropicClaude", "$env:LOCALAPPDATA\Programs\Claude", "$env:ProgramFiles\Claude", "${env:ProgramFiles(x86)}\Claude")) {
            if (Test-Path -LiteralPath $dir) { $roots.Add($dir) }
        }
        foreach ($r in $roots) {
            foreach ($rel in @("app\resources\ion-dist.asar", "resources\ion-dist.asar", "ion-dist.asar")) {
                $cand = Join-Path $r $rel
                if (Test-Path -LiteralPath $cand) { $candidates.Add($cand) }
            }
            $hit = Get-ChildItem -LiteralPath $r -Filter "ion-dist.asar" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($hit) { $candidates.Add($hit.FullName) }
        }
    }

    foreach ($asar in $candidates) {
        if ([ClaudeAsarEngine]::HasEntry($asar, "i18n/en-US.json") -or [ClaudeAsarEngine]::HasEntry($asar, "resources/i18n/en-US.json")) {
            return $asar
        }
    }
    return $null
}

function Resolve-ClaudeTarget {
    $loose = Find-ClaudeI18nFile
    if ($loose) {
        return @{
            Mode = "loose"
            Path = $loose
            EntryPath = $null
            DisplayPath = $loose
            IsStore = ($loose -like "*WindowsApps*")
        }
    }

    $asar = Find-ClaudeAsarArchive
    if ($asar) {
        $entryPath = if ([ClaudeAsarEngine]::HasEntry($asar, "i18n/en-US.json")) {
            "i18n/en-US.json"
        } elseif ([ClaudeAsarEngine]::HasEntry($asar, "resources/i18n/en-US.json")) {
            "resources/i18n/en-US.json"
        } else {
            $null
        }
        if ($entryPath) {
            return @{
                Mode = "asar"
                Path = $asar
                EntryPath = $entryPath
                DisplayPath = "${asar}!/${entryPath}"
                IsStore = ($asar -like "*WindowsApps*")
            }
        }
    }
    return $null
}

function Read-TargetRawBytes {
    param([hashtable]$Target)
    if ($Target.Mode -eq "asar") {
        return [ClaudeAsarEngine]::ReadEntryBytes($Target.Path, $Target.EntryPath)
    }
    return [System.IO.File]::ReadAllBytes($Target.Path)
}

function Read-TargetText {
    param([hashtable]$Target)
    if ($Target.Mode -eq "asar") {
        return [ClaudeAsarEngine]::ReadEntryUtf8($Target.Path, $Target.EntryPath)
    }
    return [System.IO.File]::ReadAllText($Target.Path, [System.Text.Encoding]::UTF8)
}

function Ensure-WritableFile {
    param([string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath)) { return $false }
    if (Test-FileWritable -FilePath $FilePath) { return $true }
    try {
        & takeown.exe /F "$FilePath" /A 2>&1 | Out-Null
        & icacls.exe "$FilePath" /grant "*S-1-5-32-544:F" 2>&1 | Out-Null
        & icacls.exe "$FilePath" /grant "${env:USERNAME}:(F)" 2>&1 | Out-Null
        return (Test-FileWritable -FilePath $FilePath)
    } catch {
        return $false
    }
}

function Stop-RunningWatchers {
    try {
        $procs = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
            $_.CommandLine -like "*watcher.ps1*" -and $_.ProcessId -ne $PID
        }
        foreach ($p in $procs) {
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Set-DaemonState {
    param([string]$Action)
    $scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { $null }
    $watcherSrc = if ($scriptDir) { Join-Path $scriptDir "watcher\watcher.ps1" } else { $null }

    if ($Action -eq "enable") {
        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }

        if ($watcherSrc -and (Test-Path -LiteralPath $watcherSrc)) {
            Copy-Item -LiteralPath $watcherSrc -Destination $watcherDst -Force
        } elseif (-not $Offline) {
            $tempWatcher = "$watcherDst.tmp.$([Guid]::NewGuid().ToString('N'))"
            if (Get-CdnFile -RelPath "watcher/watcher.ps1" -Dest $tempWatcher) {
                $content = [System.IO.File]::ReadAllText($tempWatcher, [System.Text.Encoding]::UTF8)
                if ($content -match "Start-ClaudeWatcherService") {
                    Move-Item -LiteralPath $tempWatcher -Destination $watcherDst -Force
                } else {
                    Remove-Item -LiteralPath $tempWatcher -Force -ErrorAction SilentlyContinue
                }
            }
        }

        if (-not (Test-Path -LiteralPath $watcherDst)) {
            Write-Msg "[!] 未找到或无法下载 watcher.ps1，跳过后台守护配置。" "Yellow"
            return $false
        }

        $cmd = "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$watcherDst`" -RunOnce -Quiet"

        try {
            $actionObj = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$watcherDst`""
            $triggerObj = New-ScheduledTaskTrigger -AtLogOn
            $settingsObj = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
            $principalObj = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
            Register-ScheduledTask -TaskName $taskName -Action $actionObj -Trigger $triggerObj -Settings $settingsObj -Principal $principalObj -Force -ErrorAction SilentlyContinue | Out-Null
        } catch {}

        Set-ItemProperty -Path $regRunKey -Name $regRunName -Value $cmd -Force -ErrorAction SilentlyContinue

        try {
            $startupDir = [Environment]::GetFolderPath('Startup')
            if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
                $wsh = New-Object -ComObject WScript.Shell
                $lnkPath = Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk"
                $shortcut = $wsh.CreateShortcut($lnkPath)
                $shortcut.TargetPath = "powershell.exe"
                $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$watcherDst`""
                $shortcut.WorkingDirectory = $cacheDir
                $shortcut.WindowStyle = 7
                $shortcut.Save()
            }
        } catch {}

        try {
            $runningWatcher = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
                ($_.CommandLine -like "*watcher.ps1*") -and $_.ProcessId -ne $PID
            }
            if (-not $runningWatcher) {
                Start-Process -FilePath "powershell.exe" -ArgumentList "-WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File `"$watcherDst`"" -WindowStyle Hidden
                Write-Msg "后台自动自愈守护进程已启动 (<10ms)！" "Green"
            }
        } catch {}

        return $true
    } elseif ($Action -eq "disable") {
        Stop-RunningWatchers
        Remove-ItemProperty -Path $regRunKey -Name $regRunName -ErrorAction SilentlyContinue
        try { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue } catch {}
        try {
            $startupDir = [Environment]::GetFolderPath('Startup')
            if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
                Remove-Item (Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk") -Force -ErrorAction SilentlyContinue
            }
        } catch {}
        return $true
    } elseif ($Action -eq "status") {
        $regExists = $null -ne (Get-ItemProperty -Path $regRunKey -Name $regRunName -ErrorAction SilentlyContinue)
        $taskExists = $null -ne (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue)
        $startupDir = [Environment]::GetFolderPath('Startup')
        $startupExists = if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
            Test-Path -LiteralPath (Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk")
        } else {
            $false
        }
        return ($regExists -or $taskExists -or $startupExists)
    }
    return $false
}

function Resolve-Dictionary {
    $scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { $null }
    $localDict = if ($scriptDir) { Join-Path $scriptDir "dist\zh-CN.json" } else { $null }

    if ($localDict -and (Test-Path -LiteralPath $localDict)) {
        Write-Msg "正在加载本地离线包翻译字典..." "Green"
        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }
        Copy-Item -LiteralPath $localDict -Destination $cachedDict -Force
        return
    }

    if (-not $Offline) {
        $expectedSha = $null
        $tempManifest = Join-Path $cacheDir ("manifest-" + [Guid]::NewGuid().ToString("N") + ".json")
        if (Get-CdnFile -RelPath "dist/manifest.json" -Dest $tempManifest) {
            try {
                $mText = [System.IO.File]::ReadAllText($tempManifest, [System.Text.Encoding]::UTF8)
                $mObj = $mText | ConvertFrom-Json
                if ($mObj -and $mObj.sha256) {
                    $expectedSha = ([string]$mObj.sha256).ToLowerInvariant()
                }
            } catch {}
            Remove-Item -LiteralPath $tempManifest -Force -ErrorAction SilentlyContinue
        }

        if ($expectedSha -and (Test-Path -LiteralPath $cachedDict)) {
            $localSha = Get-FileSha256 -FilePath $cachedDict
            if ($localSha -eq $expectedSha) {
                Write-Msg "本地词库已是最新 (SHA256 校验一致)，跳过重复下载。" "Green"
                return
            }
        }

        Write-Msg "正在通过多节点 CDN 拉取最新中文翻译字典..." "Green"
        $tempDict = Join-Path $cacheDir ("zh-CN-dl-" + [Guid]::NewGuid().ToString("N") + ".json")
        if (Get-CdnFile -RelPath "dist/zh-CN.json" -Dest $tempDict) {
            try {
                $dlSha = Get-FileSha256 -FilePath $tempDict
                $shaOk = (-not $expectedSha) -or ($dlSha -eq $expectedSha)
                $parsed = Read-JsonDictionary -FilePath $tempDict
                if ($shaOk -and ($parsed.Count -ge 15000)) {
                    Move-Item -LiteralPath $tempDict -Destination $cachedDict -Force
                    Write-Msg "已更新最新词库 ($($parsed.Count) 条词条，SHA256 校验通过)。" "Green"
                    return
                }
            } catch {}
            Remove-Item -LiteralPath $tempDict -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $cachedDict) {
            Write-Msg "[!] 在线拉取失败，已自动降级使用本地缓存字典。" "Yellow"
            return
        }
        throw "Failed to download translation dictionary. Please check your network."
    }

    if (Test-Path -LiteralPath $cachedDict) {
        Write-Msg "正在加载本地缓存字典 (-Offline)..." "Green"
        return
    }

    throw "Offline mode requested, but no local or cached dictionary found at $cachedDict."
}

function Merge-I18nDictionaryBytes {
    param(
        [Parameter(Mandatory = $true)][string]$SourceText,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$ZhDict
    )
    $enDict = Read-JsonDictionaryFromText -Text $SourceText
    $merged = New-Object System.Collections.Specialized.OrderedDictionary ([System.StringComparer]::Ordinal)
    $total = 0
    $translated = 0
    foreach ($entry in $enDict.GetEnumerator()) {
        $total++
        $k = [string]$entry.Key
        $enVal = [string]$entry.Value
        if ($ZhDict.Contains($k) -and -not [string]::IsNullOrEmpty([string]$ZhDict[$k])) {
            $merged[$k] = [string]$ZhDict[$k]
            $translated++
        } else {
            $merged[$k] = $enVal
        }
    }
    $mergedBytes = ConvertTo-CompactJsonBytes -Dict $merged
    return @{
        MergedBytes = $mergedBytes
        Total = $total
        Translated = $translated
    }
}

function Invoke-InstallPatch {
    $target = Resolve-ClaudeTarget
    if (-not $target) {
        throw "Could not locate Claude Desktop installation. Please ensure Claude is installed."
    }

    if (($target.IsStore) -or (-not (Test-FileWritable -FilePath $target.Path))) {
        Start-ElevatedSelf
    }

    Write-Msg "==========================================================" "Cyan"
    Write-Msg "     Claude Desktop Chinese Patch Universal Installer      " "Cyan"
    Write-Msg "     (Zero-Dependency Hot Patch + Auto-Healing Daemon)    " "Cyan"
    Write-Msg "==========================================================" "Cyan"
    Write-Msg "目标位置 ($($target.Mode.ToUpper())): $($target.DisplayPath)" "Green"

    if (-not (Test-Path -LiteralPath $cacheDir)) {
        New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
    }

    $currentBytes = Read-TargetRawBytes -Target $target
    $currentText = [System.Text.Encoding]::UTF8.GetString($currentBytes)
    if ((-not (Test-Path -LiteralPath $backupFile)) -and ((Get-CjkCount -Text $currentText) -lt 500)) {
        Write-Msg "正在备份官方原版语言文件到 $backupFile..." "Green"
        [System.IO.File]::WriteAllBytes($backupFile, $currentBytes)
    }

    Resolve-Dictionary

    Write-Msg "正在执行大小写敏感安全增量合并 (Zero-BOM)..." "Green"
    $zhDict = Read-JsonDictionary -FilePath $cachedDict
    $mergeRes = Merge-I18nDictionaryBytes -SourceText $currentText -ZhDict $zhDict
    $mergedBytes = $mergeRes.MergedBytes
    $total = $mergeRes.Total
    $translated = $mergeRes.Translated

    Ensure-WritableFile -FilePath $target.Path | Out-Null

    $success = $false
    $writeMode = "file"
    for ($i = 1; $i -le 5; $i++) {
        try {
            if ($target.Mode -eq "asar") {
                $writeMode = [ClaudeAsarEngine]::WriteEntryBytes($target.Path, $target.EntryPath, $mergedBytes)
            } else {
                $tempFile = Join-Path $cacheDir ("en-US-patched-" + [Guid]::NewGuid().ToString("N") + ".json")
                [System.IO.File]::WriteAllBytes($tempFile, $mergedBytes)
                try {
                    [System.IO.File]::Copy($tempFile, $target.Path, $true)
                } finally {
                    Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
                }
            }
            $success = $true
            break
        } catch {
            Start-Sleep -Milliseconds (300 * $i)
        }
    }

    if (-not $success) {
        throw "Failed to update Claude language resource. Ensure Claude is closed or run as Administrator."
    }

    if (($target.Mode -eq "asar") -and [ClaudeAsarEngine]::HasEntry($target.Path, "i18n/dynamic/en-US.json")) {
        $dynBytes = [ClaudeAsarEngine]::ReadEntryBytes($target.Path, "i18n/dynamic/en-US.json")
        $dynText = [System.Text.Encoding]::UTF8.GetString($dynBytes)
        if ((-not (Test-Path -LiteralPath $dynamicBackupFile)) -and ((Get-CjkCount -Text $dynText) -lt 10)) {
            [System.IO.File]::WriteAllBytes($dynamicBackupFile, $dynBytes)
        }
        $dynRes = Merge-I18nDictionaryBytes -SourceText $dynText -ZhDict $zhDict
        for ($i = 1; $i -le 5; $i++) {
            try {
                [void][ClaudeAsarEngine]::WriteEntryBytes($target.Path, "i18n/dynamic/en-US.json", $dynRes.MergedBytes)
                break
            } catch {
                Start-Sleep -Milliseconds (300 * $i)
            }
        }
    }

    if (-not $NoDaemon) {
        Set-DaemonState -Action "enable" | Out-Null
    }

    $pct = if ($total -gt 0) { [Math]::Round(($translated / $total) * 100, 1) } else { 0 }

    Write-Msg ""
    Write-Msg "==========================================================" "Cyan"
    Write-Msg "     [+] 汉化补丁安装成功！(Patch Successfully Installed) " "Green"
    Write-Msg "==========================================================" "Cyan"
    Write-Msg "  [*] 已汉化 $translated / $total 个语言词条 ($pct%, 模式: $writeMode)" "Yellow"
    if ($total -gt 25000 -and $pct -lt 60) {
        Write-Msg "  [*] 检测到 5.x 新版大幅扩充词库，可用 scripts/diff_upstream.py 提取新增词条" "Cyan"
    }
    Write-Msg "  [*] 重启 Claude Desktop (或按 Ctrl + R 刷新) 即可查看中文界面。" "Green"
    Write-Msg "==========================================================" "Cyan"

    if ($Restart) {
        Invoke-RestartClaude
    }
}

function Invoke-RestartClaude {
    Write-Msg "正在重启 Claude Desktop..." "Cyan"
    Get-Process -Name "Claude" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 700
    $appx = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($appx -and $appx.InstallLocation) {
        $exe = Join-Path $appx.InstallLocation "app\Claude.exe"
        if (Test-Path -LiteralPath $exe) {
            Start-Process -FilePath $exe -ErrorAction SilentlyContinue
            Write-Msg "[+] 已重新启动 Claude Desktop。" "Green"
            return
        }
        if ($appx.PackageFamilyName) {
            Start-Process "explorer.exe" -ArgumentList "shell:AppsFolder\$($appx.PackageFamilyName)!Claude" -ErrorAction SilentlyContinue
            return
        }
    }
    foreach ($dir in @("$env:LOCALAPPDATA\AnthropicClaude", "$env:LOCALAPPDATA\Programs\Claude", "$env:ProgramFiles\Claude")) {
        if (Test-Path -LiteralPath $dir) {
            $exe = Get-ChildItem -LiteralPath $dir -Filter "Claude.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($exe) {
                Start-Process -FilePath $exe.FullName -ErrorAction SilentlyContinue
                Write-Msg "[+] 已重新启动 Claude Desktop。" "Green"
                return
            }
        }
    }
    Write-Msg "[!] 未找到可执行入口，请手动打开 Claude Desktop。" "Yellow"
}

function Show-WatcherLog {
    $logPath = Join-Path $cacheDir "watcher.log"
    if (-not (Test-Path -LiteralPath $logPath)) {
        Write-Host "暂无守护进程日志 ($logPath)。" -ForegroundColor Yellow
        return
    }
    Write-Host "=== 最近 30 条自愈守护日志 ($logPath) ===" -ForegroundColor Cyan
    Get-Content -LiteralPath $logPath -Tail 30 -Encoding UTF8
}

function Invoke-RestoreBackup {
    $target = Resolve-ClaudeTarget
    if (-not $target -or -not (Test-Path -LiteralPath $backupFile)) {
        throw "Backup file or target Claude installation not found ($backupFile)."
    }
    if (($target.IsStore) -or (-not (Test-FileWritable -FilePath $target.Path))) {
        Start-ElevatedSelf
    }

    Set-DaemonState -Action "disable" | Out-Null
    Ensure-WritableFile -FilePath $target.Path | Out-Null

    $backupBytes = [System.IO.File]::ReadAllBytes($backupFile)
    $success = $false
    for ($i = 1; $i -le 5; $i++) {
        try {
            if ($target.Mode -eq "asar") {
                [void][ClaudeAsarEngine]::WriteEntryBytes($target.Path, $target.EntryPath, $backupBytes)
            } else {
                [System.IO.File]::Copy($backupFile, $target.Path, $true)
            }
            $success = $true
            break
        } catch {
            Start-Sleep -Milliseconds (300 * $i)
        }
    }
    if (-not $success) {
        throw "Failed to restore backup to $($target.DisplayPath)."
    }

    if (($target.Mode -eq "asar") -and (Test-Path -LiteralPath $dynamicBackupFile) -and [ClaudeAsarEngine]::HasEntry($target.Path, "i18n/dynamic/en-US.json")) {
        $dynBackupBytes = [System.IO.File]::ReadAllBytes($dynamicBackupFile)
        for ($i = 1; $i -le 5; $i++) {
            try {
                [void][ClaudeAsarEngine]::WriteEntryBytes($target.Path, "i18n/dynamic/en-US.json", $dynBackupBytes)
                break
            } catch {
                Start-Sleep -Milliseconds (300 * $i)
            }
        }
    }

    $backupDict = Read-JsonDictionary -FilePath $backupFile
    $restoredText = Read-TargetText -Target $target
    $restoredDict = Read-JsonDictionaryFromText -Text $restoredText
    if ($restoredDict.Count -ne $backupDict.Count) {
        throw "Restore verification mismatch: expected $($backupDict.Count) keys, got $($restoredDict.Count)."
    }
    Write-Msg "已成功还原官方原版英文语言文件并关闭后台自愈守护！" "Green"
}

function Invoke-CheckDiagnostics {
    $target = Resolve-ClaudeTarget
    $hasBackup = Test-Path -LiteralPath $backupFile
    $daemonActive = Set-DaemonState -Action "status"

    $dictKeys = 0
    $chineseRatio = 0.0
    $statusLabel = "unpatched"
    if ($target) {
        try {
            $rawText = Read-TargetText -Target $target
            $parsed = Read-JsonDictionaryFromText -Text $rawText
            $dictKeys = $parsed.Count
            if ($dictKeys -gt 0) {
                $cjkEntries = 0
                foreach ($v in $parsed.Values) {
                    if ($v -match "[\u4e00-\u9fff]") { $cjkEntries++ }
                }
                $chineseRatio = [Math]::Round($cjkEntries / $dictKeys, 4)
                if ($cjkEntries -gt 500 -or ($dictKeys -le 100 -and $chineseRatio -ge 0.4)) {
                    $statusLabel = if ($daemonActive) { "healthy" } else { "patched" }
                }
            }
        } catch {
            $statusLabel = "corrupted"
        }
    }

    $displayPath = if ($target) { $target.DisplayPath } else { $null }
    $modeLabel = if ($target) { $target.Mode } else { "none" }

    if ($Json) {
        $data = [ordered]@{
            project = "Claude-Desktop-Chinese"
            version = "2.3.0"
            platform = "windows"
            target_mode = $modeLabel
            claude_path = $displayPath
            status = $statusLabel
            tier_a_watcher_active = $daemonActive
            dictionary_keys = $dictKeys
            chinese_ratio = $chineseRatio
            i18nFile = $displayPath
            hasBackup = $hasBackup
            daemonActive = $daemonActive
            healthy = ($null -ne $target)
        }
        Write-Output ($data | ConvertTo-Json)
        return
    }

    Write-Msg "==========================================================" "Cyan"
    Write-Msg "     Claude Desktop Chinese Patch Diagnostics             " "Cyan"
    Write-Msg "==========================================================" "Cyan"
    Write-Msg "  Target Mode            : $modeLabel"
    Write-Msg "  Language File Location : $(if ($displayPath) { $displayPath } else { 'NOT FOUND' })"
    Write-Msg "  Localization Status    : $statusLabel ($dictKeys keys, ratio=$chineseRatio)"
    Write-Msg "  Original Backup File   : $(if ($hasBackup) { 'PRESENT [OK]' } else { 'MISSING' })"
    Write-Msg "  Auto-Healing Daemon    : $(if ($daemonActive) { 'ENABLED [OK]' } else { 'DISABLED' })"
    Write-Msg "==========================================================" "Cyan"
}

function Invoke-ClaudeDoctorDiagnostics {
    Write-Host "==========================================================" -ForegroundColor DarkYellow
    Write-Host "       Claude Desktop Chinese Patch System Doctor         " -ForegroundColor DarkYellow
    Write-Host "      [+] Windows Store, MSIX & ASAR Health Inspector     " -ForegroundColor DarkYellow
    Write-Host "==========================================================" -ForegroundColor DarkYellow

    $osVer = [System.Environment]::OSVersion.VersionString
    $psVer = $PSVersionTable.PSVersion.ToString()
    $is64 = [System.Environment]::Is64BitOperatingSystem
    Write-Host "`n[1/5] Operating System & Permission Level:" -ForegroundColor Yellow
    Write-Host "  * OS / PowerShell        : $osVer (64-bit: $is64) | PS $psVer" -ForegroundColor White
    $isAdmin = Test-IsAdmin
    Write-Host "  * Administrative Level   : $(if ($isAdmin) { '[PASS] Elevated (Administrator)' } else { '[INFO] Standard User (UAC auto-elevates when needed)' })" -ForegroundColor $(if ($isAdmin) { "Green" } else { "Cyan" })

    Write-Host "`n[2/5] Claude Installation & Target Detection:" -ForegroundColor Yellow
    $target = Resolve-ClaudeTarget
    $targetType = if ($target) {
        if ($target.IsStore) { "Windows Store / MSIX ($($target.Mode))" } else { "Desktop ($($target.Mode))" }
    } else {
        "NOT FOUND [FAIL]"
    }
    Write-Host "  * Target Type            : $targetType" -ForegroundColor $(if ($target) { "White" } else { "Red" })
    Write-Host "  * Language Target        : $(if ($target) { $target.DisplayPath } else { 'NOT FOUND' })" -ForegroundColor White

    Write-Host "`n[3/5] Chinese Language Resource & ACL Permission Status:" -ForegroundColor Yellow
    $fileWritable = $false
    $chineseCharCount = 0
    $jsonValid = $false
    if ($target) {
        try {
            $content = Read-TargetText -Target $target
            $chineseCharCount = Get-CjkCount -Text $content
            $parsed = Read-JsonDictionaryFromText -Text $content
            $jsonValid = ($parsed.Count -gt 0)
            $fileWritable = Test-FileWritable -FilePath $target.Path
        } catch {}
    }
    $isPatched = $chineseCharCount -gt 500
    Write-Host "  * JSON Integrity         : $(if ($jsonValid) { '[PASS] Valid UTF-8 JSON' } else { '[WARN] Unreadable or Invalid' })" -ForegroundColor $(if ($jsonValid) { "Green" } else { "Yellow" })
    Write-Host "  * Chinese Characters     : $chineseCharCount $(if ($isPatched) { '[PASS] (Translated)' } else { '[WARN] (English Original)' })" -ForegroundColor $(if ($isPatched) { "Green" } else { "Yellow" })
    Write-Host "  * ACL Write Access       : $(if ($fileWritable) { '[PASS] Unrestricted Write Access' } else { '[WARN] Protected Directory' })" -ForegroundColor $(if ($fileWritable) { "Green" } else { "Yellow" })

    Write-Host "`n[4/5] Triple-Layer Auto-Healing Daemon Status:" -ForegroundColor Yellow
    $watcherPresent = Test-Path -LiteralPath $watcherDst
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    $regExists = $null -ne (Get-ItemProperty -Path $regRunKey -Name $regRunName -ErrorAction SilentlyContinue)
    $startupDir = [Environment]::GetFolderPath('Startup')
    $lnkExists = if ($startupDir -and (Test-Path -LiteralPath $startupDir)) { Test-Path -LiteralPath (Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk") } else { $false }
    $runningWatcher = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.CommandLine -like "*watcher.ps1*" -and $_.ProcessId -ne $PID
    } | Select-Object -First 1

    Write-Host "  * Watcher Script Cached  : $(if ($watcherPresent) { '[PASS] ' + $watcherDst } else { '[WARN] Missing' })" -ForegroundColor $(if ($watcherPresent) { "Green" } else { "Yellow" })
    Write-Host "  * L1 Scheduled Task      : $(if ($task) { '[PASS] Registered (' + $task.State + ')' } else { '[WARN] Not Registered' })" -ForegroundColor $(if ($task) { "Green" } else { "Yellow" })
    Write-Host "  * L2 HKCU Registry Run   : $(if ($regExists) { '[PASS] Enabled' } else { '[WARN] Not Set' })" -ForegroundColor $(if ($regExists) { "Green" } else { "Yellow" })
    Write-Host "  * L3 Startup Folder Lnk  : $(if ($lnkExists) { '[PASS] Present' } else { '[WARN] Missing' })" -ForegroundColor $(if ($lnkExists) { "Green" } else { "Yellow" })
    Write-Host "  * Active Background PID  : $(if ($runningWatcher) { '[PASS] PID ' + $runningWatcher.ProcessId } else { '[INFO] Not Running' })" -ForegroundColor $(if ($runningWatcher) { "Green" } else { "Cyan" })

    Write-Host "`n[5/5] Multi-Mirror Global CDN Network Latencies:" -ForegroundColor Yellow
    $mirrors = @(
        @{ Name = "Fastly CDN  "; Url = "https://fastly.jsdelivr.net/gh/$repoOwner/$repoName@main/dist/zh-CN.json" },
        @{ Name = "jsDelivr CDN"; Url = "https://cdn.jsdelivr.net/gh/$repoOwner/$repoName@main/dist/zh-CN.json" },
        @{ Name = "ghfast Proxy"; Url = "https://ghfast.top/https://raw.githubusercontent.com/$repoOwner/$repoName/main/dist/zh-CN.json" },
        @{ Name = "GitHub Raw  "; Url = "https://raw.githubusercontent.com/$repoOwner/$repoName/main/dist/zh-CN.json" }
    )
    foreach ($m in $mirrors) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $req = [System.Net.WebRequest]::Create($m.Url)
            $req.Method = "HEAD"
            $req.Timeout = 4000
            $req.UserAgent = "ClaudeDoctor/2.2"
            $resp = $req.GetResponse()
            $sw.Stop()
            $resp.Close()
            Write-Host "  * $($m.Name) : [PASS] $($sw.ElapsedMilliseconds) ms" -ForegroundColor Green
        } catch {
            Write-Host "  * $($m.Name) : [WARN] Connection failed/timeout" -ForegroundColor Yellow
        }
    }

    $daemonHealthy = $watcherPresent -and ($task -or $regExists -or $lnkExists)
    $overallScore = 100
    if (-not $target) { $overallScore -= 50 }
    if (-not $isPatched) { $overallScore -= 30 }
    if (-not $fileWritable) { $overallScore -= 10 }
    if (-not $daemonHealthy) { $overallScore -= 10 }

    Write-Host "`n==========================================================" -ForegroundColor DarkYellow
    Write-Host "  Doctor Health Score : $overallScore / 100" -ForegroundColor $(if ($overallScore -ge 80) { "Green" } elseif ($overallScore -ge 50) { "Yellow" } else { "Red" })
    if ($overallScore -ge 80) {
        Write-Host "  Diagnostic Status   : HEALTHY [Claude Localization Active & Protected]" -ForegroundColor Green
    } else {
        Write-Host "  Remediation Action  : Run 'powershell -ExecutionPolicy Bypass -File install.ps1' to auto-repair." -ForegroundColor Yellow
    }
    Write-Host "==========================================================`n" -ForegroundColor DarkYellow
    if ($overallScore -ge 80) { return 0 } else { return 1 }
}

if ($Log) { Show-WatcherLog; exit 0 }
if ($Doctor) {
    $res = Invoke-ClaudeDoctorDiagnostics
    exit $res
}
if ($Check) { Invoke-CheckDiagnostics; exit 0 }
if ($Restore -or $Uninstall) { Invoke-RestoreBackup; exit 0 }
if ($DaemonOn -or ($Daemon -eq "enable")) {
    $ok = Set-DaemonState -Action "enable"
    if ($ok) { exit 0 } else { exit 1 }
}
if ($DaemonOff -or ($Daemon -eq "disable")) {
    Set-DaemonState -Action "disable" | Out-Null
    exit 0
}
if ($Daemon -eq "status") {
    $st = Set-DaemonState -Action "status"
    $label = if ($st) { "ENABLED" } else { "DISABLED" }
    Write-Msg "Auto-Healing Daemon Status: $label" "Cyan"
    if ($st) { exit 0 } else { exit 1 }
}

Invoke-InstallPatch
