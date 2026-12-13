# ============================================================
#  Claude Desktop Chinese Language Patch Uninstaller
#  Stops daemon, removes persistence, and restores en-US.json
# ============================================================

param(
    [Parameter(Mandatory=$false)][Alias("q")][switch]$Quiet,
    [Parameter(Mandatory=$false)][Alias("p")][string]$Path,
    [Parameter(Mandatory=$false)][switch]$PurgeCache
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = "Stop"

$repoOwner = "good9527"
$repoName = "Claude-Desktop-Chinese"
$PatchDir = Join-Path $env:LOCALAPPDATA "Claude-Chinese-Patch"
$BackupFile = Join-Path $PatchDir "en-US-original.json"
$DynamicBackupFile = Join-Path $PatchDir "en-US-dynamic-original.json"
$regRunKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$regRunName = "ClaudeDesktopChineseAutoHeal"
$taskName = "ClaudeDesktopChineseWatcher"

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

function Write-Step {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$Color = "Yellow"
    )
    if (-not $Quiet) {
        Write-Host ""
        Write-Host $Message -ForegroundColor $Color
    }
}

function Write-Info {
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

function Read-JsonDictionaryFromText {
    param([Parameter(Mandatory = $true)][string]$Text)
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
    param([Parameter(Mandatory = $true)][string]$FilePath)
    $text = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
    return (Read-JsonDictionaryFromText -Text $text)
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
            $wc.Headers.Add("User-Agent", "ClaudeChineseUninstaller/2.2")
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

function Start-ElevatedSelf {
    if (Test-IsAdmin) { return }
    $tempDownloaded = $false
    $script = if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) {
        $PSCommandPath
    } else {
        $temp = Join-Path $env:TEMP "claude_uninstall_elevated.ps1"
        if (-not (Get-CdnFile -RelPath "uninstall.ps1" -Dest $temp)) {
            throw "Failed to elevate uninstaller. Please run PowerShell as Administrator."
        }
        $tempDownloaded = $true
        $temp
    }

    $parts = New-Object System.Collections.Generic.List[string]
    if ($Quiet) { $parts.Add("-Quiet") }
    if ($PurgeCache) { $parts.Add("-PurgeCache") }
    if ($Path) { $parts.Add("-Path `"$($Path.Replace('"', '\"'))`"") }
    $fwd = $parts -join " "
    $cmdBody = "& '$script' $fwd; `$ec = `$LASTEXITCODE; if (`$ec -eq `$null) { `$ec = 0 }; exit `$ec"
    $psArgs = "-NoProfile -ExecutionPolicy Bypass -Command `"$cmdBody`""

    try {
        $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $psArgs -Verb RunAs -PassThru
        $proc.WaitForExit()
        exit $proc.ExitCode
    } finally {
        if ($tempDownloaded) {
            Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
        }
    }
}

function Find-ClaudeTarget {
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        if ($Path -like "*en-US.json") {
            return @{ Mode = "loose"; File = $Path; EntryPath = $null; Exe = $null; Label = "Custom Path" }
        }
        if ($Path -like "*.asar") {
            $ep = if ([ClaudeAsarEngine]::HasEntry($Path, "i18n/en-US.json")) { "i18n/en-US.json" } elseif ([ClaudeAsarEngine]::HasEntry($Path, "resources/i18n/en-US.json")) { "resources/i18n/en-US.json" } else { $null }
            if ($ep) { return @{ Mode = "asar"; File = $Path; EntryPath = $ep; Exe = $null; Label = "Custom ASAR" } }
        }
        $cand = Join-Path $Path "app\resources\ion-dist\i18n\en-US.json"
        if (Test-Path -LiteralPath $cand) {
            return @{ Mode = "loose"; File = $cand; EntryPath = $null; Exe = (Join-Path $Path "app\Claude.exe"); Label = "Custom Path" }
        }
        $found = Get-ChildItem -LiteralPath $Path -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return @{ Mode = "loose"; File = $found.FullName; EntryPath = $null; Exe = $null; Label = "Custom Path" } }
        foreach ($rel in @("app\resources\ion-dist.asar", "resources\ion-dist.asar", "ion-dist.asar")) {
            $asarCand = Join-Path $Path $rel
            if ((Test-Path -LiteralPath $asarCand) -and [ClaudeAsarEngine]::HasEntry($asarCand, "i18n/en-US.json")) {
                return @{ Mode = "asar"; File = $asarCand; EntryPath = "i18n/en-US.json"; Exe = (Join-Path $Path "app\Claude.exe"); Label = "Custom ASAR" }
            }
        }
    }

    $appx = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($appx -and $appx.InstallLocation) {
        $cand = Join-Path $appx.InstallLocation "app\resources\ion-dist\i18n\en-US.json"
        if (Test-Path -LiteralPath $cand) {
            return @{ Mode = "loose"; File = $cand; EntryPath = $null; Exe = (Join-Path $appx.InstallLocation "app\Claude.exe"); Label = "Microsoft Store v$($appx.Version)" }
        }
        $found = Get-ChildItem -LiteralPath $appx.InstallLocation -Filter "en-US.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) {
            return @{ Mode = "loose"; File = $found.FullName; EntryPath = $null; Exe = (Join-Path $appx.InstallLocation "app\Claude.exe"); Label = "Microsoft Store v$($appx.Version)" }
        }
        $asarCand = Join-Path $appx.InstallLocation "app\resources\ion-dist.asar"
        if (-not (Test-Path -LiteralPath $asarCand)) {
            $asarHit = Get-ChildItem -LiteralPath $appx.InstallLocation -Filter "ion-dist.asar" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($asarHit) { $asarCand = $asarHit.FullName }
        }
        if ((Test-Path -LiteralPath $asarCand) -and [ClaudeAsarEngine]::HasEntry($asarCand, "i18n/en-US.json")) {
            return @{ Mode = "asar"; File = $asarCand; EntryPath = "i18n/en-US.json"; Exe = (Join-Path $appx.InstallLocation "app\Claude.exe"); Label = "Microsoft Store v$($appx.Version) (ASAR)" }
        }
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
            if ($found) {
                $exeFound = Get-ChildItem -LiteralPath $dir -Filter "Claude.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                return @{ Mode = "loose"; File = $found.FullName; EntryPath = $null; Exe = $(if ($exeFound) { $exeFound.FullName } else { $null }); Label = "Win32 Desktop" }
            }
            $asarHit = Get-ChildItem -LiteralPath $dir -Filter "ion-dist.asar" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($asarHit -and [ClaudeAsarEngine]::HasEntry($asarHit.FullName, "i18n/en-US.json")) {
                $exeFound = Get-ChildItem -LiteralPath $dir -Filter "Claude.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                return @{ Mode = "asar"; File = $asarHit.FullName; EntryPath = "i18n/en-US.json"; Exe = $(if ($exeFound) { $exeFound.FullName } else { $null }); Label = "Win32 Desktop (ASAR)" }
            }
        }
    }
    return $null
}

function Disable-AutoHealDaemon {
    try {
        $procs = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
            $_.CommandLine -like "*watcher.ps1*" -and $_.ProcessId -ne $PID
        }
        foreach ($p in $procs) {
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        }
    } catch {}

    Remove-ItemProperty -Path $regRunKey -Name $regRunName -ErrorAction SilentlyContinue
    try { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue } catch {}
    try {
        $startupDir = [Environment]::GetFolderPath('Startup')
        if ($startupDir -and (Test-Path -LiteralPath $startupDir)) {
            Remove-Item (Join-Path $startupDir "ClaudeDesktopChineseWatcher.lnk") -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Wait-ForExit {
    param([Parameter(Mandatory = $true)][string]$ProcessName)
    $running = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue
    if (-not $running) { return }
    $running | Stop-Process -Force -ErrorAction SilentlyContinue
    for ($i = 1; $i -le 10; $i++) {
        Start-Sleep -Milliseconds 400
        if (-not (Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)) {
            return
        }
    }
    throw "$ProcessName is still running. Please close it and run this script again."
}

function Replace-ProtectedTarget {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][hashtable]$Target
    )
    Ensure-WritableFile -FilePath $Target.File | Out-Null
    $rawBytes = [System.IO.File]::ReadAllBytes($Source)
    for ($i = 1; $i -le 5; $i++) {
        try {
            if ($Target.Mode -eq "asar") {
                [void][ClaudeAsarEngine]::WriteEntryBytes($Target.File, $Target.EntryPath, $rawBytes)
            } else {
                [System.IO.File]::Copy($Source, $Target.File, $true)
            }
            return
        } catch {
            if ($i -eq 5) { throw }
            Start-Sleep -Milliseconds (400 * $i)
        }
    }
}

Write-Info ""
Write-Info "==========================================" "Cyan"
Write-Info "  Claude Chinese Patch - Uninstall" "Cyan"
Write-Info "==========================================" "Cyan"

try {
    if (-not (Test-Path -LiteralPath $BackupFile)) {
        throw "Backup file was not found: $BackupFile. Run the installer once to create a backup, or reinstall Claude."
    }

    Write-Step "[1/5] Detecting Claude installation..."
    $target = Find-ClaudeTarget
    if (-not $target) {
        throw "Claude Desktop installation was not found."
    }
    Write-Info "  Found: $($target.Label)" "Green"
    Write-Info "  Target: $($target.File)" "Gray"

    if (($target.File -like "*WindowsApps*") -or (-not (Test-FileWritable -FilePath $target.File))) {
        Start-ElevatedSelf
    }

    Write-Step "[2/5] Stopping auto-healing daemon..."
    Disable-AutoHealDaemon
    Write-Info "  Daemon stopped and autostart entries removed." "Green"

    Write-Step "[3/5] Closing Claude..."
    Wait-ForExit -ProcessName "Claude"
    Write-Info "  Done." "Green"

    Write-Step "[4/5] Restoring original English..."
    $backupData = Read-JsonDictionary -FilePath $BackupFile
    $backupKeyCount = $backupData.Count

    Replace-ProtectedTarget -Source $BackupFile -Target $target
    if (($target.Mode -eq "asar") -and (Test-Path -LiteralPath $DynamicBackupFile) -and [ClaudeAsarEngine]::HasEntry($target.File, "i18n/dynamic/en-US.json")) {
        $dynRawBytes = [System.IO.File]::ReadAllBytes($DynamicBackupFile)
        for ($i = 1; $i -le 5; $i++) {
            try {
                [void][ClaudeAsarEngine]::WriteEntryBytes($target.File, "i18n/dynamic/en-US.json", $dynRawBytes)
                break
            } catch {
                Start-Sleep -Milliseconds (300 * $i)
            }
        }
    }

    $restoredText = if ($target.Mode -eq "asar") {
        [ClaudeAsarEngine]::ReadEntryUtf8($target.File, $target.EntryPath)
    } else {
        [System.IO.File]::ReadAllText($target.File, [System.Text.Encoding]::UTF8)
    }
    $verifyData = Read-JsonDictionaryFromText -Text $restoredText
    $verifyKeyCount = $verifyData.Count
    if ($verifyKeyCount -ne $backupKeyCount) {
        throw "Verification failed: expected $backupKeyCount keys, found $verifyKeyCount."
    }
    Write-Info "  Restored and verified ($verifyKeyCount keys)." "Green"

    if ($PurgeCache -and (Test-Path -LiteralPath $PatchDir)) {
        Remove-Item -LiteralPath $PatchDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Info "  Cache directory purged." "Gray"
    }

    Write-Step "[5/5] Starting Claude..."
    if ($target.Exe -and (Test-Path -LiteralPath $target.Exe) -and -not $Quiet) {
        Start-Process -FilePath $target.Exe -ErrorAction SilentlyContinue
        Write-Info "  Claude started." "Green"
    } else {
        Write-Info "  Restore complete." "Green"
    }

    Write-Info ""
    Write-Info "==========================================" "Cyan"
    Write-Info "  Done! Claude restored to English." "Cyan"
    Write-Info "==========================================" "Cyan"
    Write-Info ""
} catch {
    Write-Host ""
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host ""
    if (-not $Quiet) {
        Read-Host "Press Enter to exit"
    }
    exit 1
}

if (-not $Quiet) {
    Read-Host "Press Enter to exit"
}
