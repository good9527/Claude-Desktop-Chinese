param(
    [Parameter(Mandatory=$false)][switch]$RegisterTask,
    [Parameter(Mandatory=$false)][switch]$UnregisterTask,
    [Parameter(Mandatory=$false)][ValidateSet("enable", "disable", "status", "")][string]$Daemon = "",
    [Parameter(Mandatory=$false)][switch]$DaemonOn,
    [Parameter(Mandatory=$false)][switch]$DaemonOff,
    [Parameter(Mandatory=$false)][switch]$Status,
    [Parameter(Mandatory=$false)][switch]$RunOnce,
    [Parameter(Mandatory=$false)][switch]$Check,
    [Parameter(Mandatory=$false)][switch]$Json,
    [Parameter(Mandatory=$false)][string]$Path,
    [Parameter(Mandatory=$false)][switch]$Quiet
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = "SilentlyContinue"

$repoOwner = "good9527"
$repoName = "Claude-Desktop-Chinese"
$cacheDir = Join-Path $env:LOCALAPPDATA "Claude-Chinese-Patch"
$cachedDict = Join-Path $cacheDir "zh-CN.json"
$canonicalWatcher = Join-Path $cacheDir "watcher.ps1"
$logFile = Join-Path $cacheDir "watcher.log"
$taskName = "ClaudeDesktopChineseWatcher"
$regRunKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$regRunName = "ClaudeDesktopChineseAutoHeal"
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
    Add-Type -TypeDefinition $asarEngineCode -Language CSharp -ErrorAction SilentlyContinue
}

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss.fff")
    $logLine = "[$timestamp] [$Level] $Message"
    if (-not $Quiet) {
        switch ($Level) {
            "ERROR"   { Write-Host $logLine -ForegroundColor Red }
            "WARN"    { Write-Host $logLine -ForegroundColor Yellow }
            "SUCCESS" { Write-Host $logLine -ForegroundColor Green }
            default   { Write-Host $logLine -ForegroundColor Gray }
        }
    }
    try {
        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }
        if ((Test-Path -LiteralPath $logFile) -and ((Get-Item -LiteralPath $logFile).Length -gt 524288)) {
            $tail = Get-Content -LiteralPath $logFile -Tail 200 -Encoding UTF8 -ErrorAction SilentlyContinue
            [System.IO.File]::WriteAllLines($logFile, [string[]]$tail, $utf8NoBom)
        }
        [System.IO.File]::AppendAllText($logFile, $logLine + [Environment]::NewLine, $utf8NoBom)
    } catch {}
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

function Get-CdnFile {
    param([string]$RelPath, [string]$Dest)
    $mirrors = @(
        "https://fastly.jsdelivr.net/gh/$repoOwner/$repoName@main/$RelPath",
        "https://cdn.jsdelivr.net/gh/$repoOwner/$repoName@main/$RelPath",
        "https://ghfast.top/https://raw.githubusercontent.com/$repoOwner/$repoName/main/$RelPath",
        "https://raw.githubusercontent.com/$repoOwner/$repoName/main/$RelPath"
    )
    $tmp = "$Dest.tmp.$([Guid]::NewGuid().ToString('N'))"
    foreach ($url in $mirrors) {
        try {
            $wc = New-Object System.Net.WebClient
            $wc.Encoding = [System.Text.Encoding]::UTF8
            $wc.Headers.Add("User-Agent", "ClaudeChineseWatcher/2.2")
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
            }
        }
    }
    return $null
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
    try {
        $stream = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
        $stream.Close()
        return $true
    } catch {
        try {
            & takeown.exe /F "$FilePath" /A 2>&1 | Out-Null
            & icacls.exe "$FilePath" /grant "*S-1-5-32-544:F" 2>&1 | Out-Null
            & icacls.exe "$FilePath" /grant "${env:USERNAME}:(F)" 2>&1 | Out-Null
            $stream = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
            $stream.Close()
            return $true
        } catch {
            return $false
        }
    }
}

function Get-CjkCount {
    param([string]$Text)
    if (-not $Text) { return 0 }
    return ([regex]::Matches($Text, "[\u4e00-\u9fff]")).Count
}

function Apply-ClaudePatch {
    param([hashtable]$Target, [string]$DictFile)

    if (-not $Target -or -not (Test-Path -LiteralPath $Target.Path)) {
        Write-Log "Target i18n resource not found." "ERROR"
        return $false
    }
    if (-not $DictFile -or -not (Test-Path -LiteralPath $DictFile)) {
        Write-Log "Translation dictionary file not found: $DictFile" "ERROR"
        return $false
    }

    try {
        $enText = Read-TargetText -Target $Target
        $enDict = Read-JsonDictionaryFromText -Text $enText
        $zhDict = Read-JsonDictionary -FilePath $DictFile

        if ($enDict.Count -eq 0 -or $zhDict.Count -lt 1000) {
            Write-Log "Dictionary sanity check failed (en=$($enDict.Count), zh=$($zhDict.Count))." "ERROR"
            return $false
        }

        $merged = New-Object System.Collections.Specialized.OrderedDictionary ([System.StringComparer]::Ordinal)
        $total = 0
        $translated = 0

        foreach ($entry in $enDict.GetEnumerator()) {
            $total++
            $k = [string]$entry.Key
            $enVal = [string]$entry.Value
            if ($zhDict.Contains($k) -and -not [string]::IsNullOrEmpty([string]$zhDict[$k])) {
                $merged[$k] = [string]$zhDict[$k]
                $translated++
            } else {
                $merged[$k] = $enVal
            }
        }

        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }
        $mergedBytes = ConvertTo-CompactJsonBytes -Dict $merged

        Ensure-WritableFile -FilePath $Target.Path | Out-Null
        $success = $false
        $writeMode = "file"
        for ($i = 1; $i -le 5; $i++) {
            try {
                if ($Target.Mode -eq "asar") {
                    $writeMode = [ClaudeAsarEngine]::WriteEntryBytes($Target.Path, $Target.EntryPath, $mergedBytes)
                } else {
                    $tempFile = Join-Path $cacheDir ("en-US-patched-" + [Guid]::NewGuid().ToString("N") + ".json")
                    [System.IO.File]::WriteAllBytes($tempFile, $mergedBytes)
                    try {
                        [System.IO.File]::Copy($tempFile, $Target.Path, $true)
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

        if ($success) {
            if (($Target.Mode -eq "asar") -and [ClaudeAsarEngine]::HasEntry($Target.Path, "i18n/dynamic/en-US.json")) {
                try {
                    $dynText = [ClaudeAsarEngine]::ReadEntryUtf8($Target.Path, "i18n/dynamic/en-US.json")
                    $dynDict = Read-JsonDictionaryFromText -Text $dynText
                    $dynMerged = New-Object System.Collections.Specialized.OrderedDictionary ([System.StringComparer]::Ordinal)
                    foreach ($entry in $dynDict.GetEnumerator()) {
                        $dk = [string]$entry.Key
                        $dv = [string]$entry.Value
                        if ($zhDict.Contains($dk) -and -not [string]::IsNullOrEmpty([string]$zhDict[$dk])) {
                            $dynMerged[$dk] = [string]$zhDict[$dk]
                        } else {
                            $dynMerged[$dk] = $dv
                        }
                    }
                    $dynBytes = ConvertTo-CompactJsonBytes -Dict $dynMerged
                    for ($j = 1; $j -le 5; $j++) {
                        try {
                            [void][ClaudeAsarEngine]::WriteEntryBytes($Target.Path, "i18n/dynamic/en-US.json", $dynBytes)
                            break
                        } catch {
                            Start-Sleep -Milliseconds (300 * $j)
                        }
                    }
                } catch {}
            }
            Write-Log "Successfully patched Claude ($($Target.Mode)/${writeMode}: $translated / $total keys translated)!" "SUCCESS"
            return $true
        } else {
            Write-Log "Failed to update $($Target.DisplayPath) (file locked or permission denied)." "WARN"
            return $false
        }
    } catch {
        Write-Log "Patch execution error: $($_.Exception.Message)" "ERROR"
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

    if ($Action -eq "enable") {
        if (-not (Test-Path -LiteralPath $cacheDir)) {
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
        }
        if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath) -and ($PSCommandPath -ne $canonicalWatcher)) {
            Copy-Item -LiteralPath $PSCommandPath -Destination $canonicalWatcher -Force
        } elseif (-not (Test-Path -LiteralPath $canonicalWatcher)) {
            Get-CdnFile -RelPath "watcher/watcher.ps1" -Dest $canonicalWatcher | Out-Null
        }

        $runOnceCmd = "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$canonicalWatcher`" -RunOnce -Quiet"

        try {
            $actionObj = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$canonicalWatcher`""
            $triggerObj = New-ScheduledTaskTrigger -AtLogOn
            $settingsObj = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
            $principalObj = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
            Register-ScheduledTask -TaskName $taskName -Action $actionObj -Trigger $triggerObj -Settings $settingsObj -Principal $principalObj -Force -ErrorAction SilentlyContinue | Out-Null
        } catch {}

        Set-ItemProperty -Path $regRunKey -Name $regRunName -Value $runOnceCmd -Force -ErrorAction SilentlyContinue

        try {
            $startupDir = [Environment]::GetFolderPath('Startup')
            if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
                $wsh = New-Object -ComObject WScript.Shell
                $lnkPath = Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk"
                $shortcut = $wsh.CreateShortcut($lnkPath)
                $shortcut.TargetPath = "powershell.exe"
                $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$canonicalWatcher`""
                $shortcut.WorkingDirectory = $cacheDir
                $shortcut.WindowStyle = 7
                $shortcut.Save()
            }
        } catch {}

        try {
            $runningWatcher = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
                ($_.CommandLine -like "*watcher.ps1*") -and $_.ProcessId -ne $PID
            }
            if (-not $runningWatcher -and (Test-Path -LiteralPath $canonicalWatcher)) {
                Start-Process -FilePath "powershell.exe" -ArgumentList "-WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File `"$canonicalWatcher`"" -WindowStyle Hidden
                Write-Log "Background auto-healing watcher process spawned successfully!" "SUCCESS"
            }
        } catch {}

        Write-Log "Auto-healing daemon enabled (Task + Registry + Startup Folder)." "SUCCESS"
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
        Write-Log "Auto-healing daemon disabled and background processes stopped." "WARN"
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

function Resolve-DictSource {
    $scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { $cacheDir }
    $repoRoot = Split-Path $scriptDir -Parent
    $localCandidates = @(
        (Join-Path $repoRoot "dist\zh-CN.json"),
        (Join-Path $scriptDir "dist\zh-CN.json"),
        $cachedDict
    )
    foreach ($cand in $localCandidates) {
        if ($cand -and (Test-Path -LiteralPath $cand)) {
            return $cand
        }
    }
    if (-not (Test-Path -LiteralPath $cacheDir)) {
        New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
    }
    if (Get-CdnFile -RelPath "dist/zh-CN.json" -Dest $cachedDict) {
        return $cachedDict
    }
    return $null
}

function Start-ClaudeWatcherService {
    $createdNew = $false
    $mutex = New-Object System.Threading.Mutex($true, "Local\ClaudeDesktopChineseWatcherMutex", [ref]$createdNew)
    if (-not $createdNew) {
        Write-Log "Another watcher instance is already running. Exiting duplicate instance." "INFO"
        return
    }

    try {
        Write-Log "Starting Claude Desktop background auto-healing service..." "INFO"

        $dictSource = Resolve-DictSource
        $cachedTarget = Resolve-ClaudeTarget
        if ($cachedTarget -and $dictSource) {
            try {
                $txt = Read-TargetText -Target $cachedTarget
                if ((Get-CjkCount -Text $txt) -lt 500) {
                    Apply-ClaudePatch -Target $cachedTarget -DictFile $dictSource | Out-Null
                }
            } catch {}
        }

        Write-Log "Claude Desktop Watcher active. Entering 10-second fast heartbeat loop..." "SUCCESS"

        $lastCheckedUtc = [DateTime]::MinValue
        $lastTargetLength = -1
        if ($cachedTarget -and (Test-Path -LiteralPath $cachedTarget.Path)) {
            $initialItem = Get-Item -LiteralPath $cachedTarget.Path -ErrorAction SilentlyContinue
            if ($initialItem) {
                $lastCheckedUtc = $initialItem.LastWriteTimeUtc
                $lastTargetLength = $initialItem.Length
            }
        }

        $tick = 0
        while ($true) {
            Start-Sleep -Seconds 10
            $tick++
            try {
                if (-not $cachedTarget -or -not (Test-Path -LiteralPath $cachedTarget.Path) -or ($tick % 6 -eq 0)) {
                    $discovered = Resolve-ClaudeTarget
                    if ($discovered -and (-not $cachedTarget -or ($discovered.DisplayPath -ne $cachedTarget.DisplayPath))) {
                        Write-Log "Detected new Claude installation target: $($discovered.DisplayPath)" "WARN"
                        $cachedTarget = $discovered
                        $lastCheckedUtc = [DateTime]::MinValue
                        $lastTargetLength = -1
                    }
                }

                if ($cachedTarget -and (Test-Path -LiteralPath $cachedTarget.Path)) {
                    $item = Get-Item -LiteralPath $cachedTarget.Path -ErrorAction SilentlyContinue
                    if ($item -and (($item.LastWriteTimeUtc -ne $lastCheckedUtc) -or ($item.Length -ne $lastTargetLength))) {
                        $lastCheckedUtc = $item.LastWriteTimeUtc
                        $lastTargetLength = $item.Length

                        $txt = Read-TargetText -Target $cachedTarget
                        if ((Get-CjkCount -Text $txt) -lt 500) {
                            if (-not $dictSource -or -not (Test-Path -LiteralPath $dictSource)) {
                                $dictSource = Resolve-DictSource
                            }
                            if ($dictSource) {
                                Write-Log "Official update detected in Claude ($($cachedTarget.DisplayPath))! Auto-healing..." "WARN"
                                Apply-ClaudePatch -Target $cachedTarget -DictFile $dictSource | Out-Null
                                $newItem = Get-Item -LiteralPath $cachedTarget.Path -ErrorAction SilentlyContinue
                                if ($newItem) {
                                    $lastCheckedUtc = $newItem.LastWriteTimeUtc
                                    $lastTargetLength = $newItem.Length
                                }
                            }
                        }
                    }
                }
            } catch {}
        }
    } finally {
        try {
            $mutex.ReleaseMutex()
            $mutex.Dispose()
        } catch {}
    }
}

if ($RegisterTask -or $DaemonOn -or ($Daemon -eq "enable")) {
    Set-DaemonState -Action "enable" | Out-Null
    exit 0
}
if ($UnregisterTask -or $DaemonOff -or ($Daemon -eq "disable")) {
    Set-DaemonState -Action "disable" | Out-Null
    exit 0
}
if (($Daemon -eq "status") -or $Status) {
    $st = Set-DaemonState -Action "status"
    $statusLabel = if ($st) { "ENABLED" } else { "DISABLED" }
    Write-Host "Auto-Healing Daemon Status: $statusLabel"
    if ($st) { exit 0 } else { exit 1 }
}

$target = Resolve-ClaudeTarget
$dictSource = Resolve-DictSource

if ($Check) {
    $daemonActive = Set-DaemonState -Action "status"
    $displayPath = if ($target) { $target.DisplayPath } else { $null }
    if ($Json) {
        $payload = @{
            mode = $(if ($target) { $target.Mode } else { "none" })
            i18nFile = $displayPath
            dictSource = $dictSource
            daemonActive = $daemonActive
            healthy = ($null -ne $target -and $null -ne $dictSource)
        }
        Write-Output ($payload | ConvertTo-Json)
        if ($target) { exit 0 } else { exit 1 }
    }
    $i18nDisplay = if ($displayPath) { $displayPath } else { "NOT FOUND" }
    $dictDisplay = if ($dictSource) { $dictSource } else { "NOT FOUND" }
    $daemonDisplay = if ($daemonActive) { "ENABLED [OK]" } else { "DISABLED" }
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host "     Claude Desktop Chinese Patch Diagnostics             " -ForegroundColor Cyan
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host "  Target Mode         : $(if ($target) { $target.Mode } else { 'none' })"
    Write-Host "  i18n Target         : $i18nDisplay"
    Write-Host "  Dictionary Location : $dictDisplay"
    Write-Host "  Auto-Healing Daemon : $daemonDisplay"
    Write-Host "==========================================================" -ForegroundColor Cyan
    if ($target) { exit 0 } else { exit 1 }
}

if ($RunOnce) {
    if ($target -and $dictSource) {
        $res = Apply-ClaudePatch -Target $target -DictFile $dictSource
        if ($res) { exit 0 } else { exit 1 }
    }
    exit 1
}

Start-ClaudeWatcherService
