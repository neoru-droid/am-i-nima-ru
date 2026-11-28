using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;
using NeoruInstallerSkin;

[assembly: AssemblyTitle("Am I Nima - Русификатор")]
[assembly: AssemblyDescription("Установщик русского перевода текста, 9 шрифтов и дневника для Am I Nima")]
[assembly: AssemblyCompany("neoru-droid")]
[assembly: AssemblyProduct("Am I Nima - Русификатор")]
[assembly: AssemblyCopyright("Copyright (c) 2026 neoru-droid")]
[assembly: ComVisible(false)]
[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyFileVersion("1.1.0.0")]

namespace AmINimaRuSetup
{
    internal static class ModConfig
    {
        public const int TargetAppId = 3224600;
        public const string ModVersion = "1.1";
        public const string GameTitle = "Am I Nima";
        public const string GameTitleUpper = "AM I NIMA";
        public const string SubtitleText = "Перевод всей игры (12 000+ строк), 9 шрифтов и дневник · патч 1.0.4";
        public const string SetupExeName = "AmINima-RU-Setup.exe";

        public const string DefaultGameFolderName = "Am I Nima";
        public const string AltGameFolderName = "Am.I.Nima";
        public const string GameExeName = "Am I Nima.exe";
        public const string DataDirName = "Am I Nima_Data";

        public const string EmbeddedResourceName = "ru_payload.gz";
        public const string BoostyUrl = "https://boosty.to/cd_tixo?utm_source=installer&utm_medium=ru&utm_campaign=am_i_nima";
        public const string CatalogUrl = "https://neoru-droid.github.io/games/am-i-nima/?utm_source=installer&utm_medium=ru&utm_campaign=am_i_nima";
        public const string GithubUrl = "https://github.com/neoru-droid/am-i-nima-ru";
        public const string TelegramUrl = "https://t.me/neoru_droid";

        public static SkinSpec CreateSkin()
        {
            return SkinSpec.CreatePixelSharp(
                Color.FromArgb(0x07, 0x11, 0x15),
                Color.FromArgb(0x0F, 0x1F, 0x26),
                Color.FromArgb(0x05, 0x0C, 0x0F),
                Color.FromArgb(0x23, 0x4E, 0x58),
                Color.FromArgb(0x32, 0xE7, 0x9A),
                Color.FromArgb(0x07, 0x14, 0x18));
        }

        public static string BuildBoostyUrl() { return BoostyUrl; }
        public static string BuildCatalogUrl() { return CatalogUrl; }
        public static string GetTelegramUrl() { return TelegramUrl; }
    }

    internal enum CliMode { Gui, Status, Install, Uninstall, RenderPreview }

    internal sealed class CliArgs
    {
        public CliMode Mode = CliMode.Gui;
        public string GameDir;
        public bool Help;
        public string PreviewInitPath;
        public string PreviewDonePath;

        public static bool TryParse(string[] args, out CliArgs parsed, out string error)
        {
            parsed = new CliArgs();
            error = null;
            if (args == null) return true;
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i] ?? string.Empty;
                if (Eq(a, "--help") || Eq(a, "-h") || Eq(a, "/?")) parsed.Help = true;
                else if (Eq(a, "--status")) parsed.Mode = CliMode.Status;
                else if (Eq(a, "--install")) parsed.Mode = CliMode.Install;
                else if (Eq(a, "--uninstall")) parsed.Mode = CliMode.Uninstall;
                else if (Eq(a, "--game-dir"))
                {
                    if (i + 1 >= args.Length) { error = "После --game-dir укажите путь к папке игры."; return false; }
                    parsed.GameDir = args[++i];
                }
                else if (a.StartsWith("--game-dir=", StringComparison.OrdinalIgnoreCase))
                {
                    parsed.GameDir = a.Substring("--game-dir=".Length);
                }
                else if (Eq(a, "--render-preview"))
                {
                    if (i + 2 < args.Length && IsPng(args[i + 1]) && IsPng(args[i + 2]))
                    {
                        parsed.Mode = CliMode.RenderPreview;
                        parsed.PreviewInitPath = args[++i];
                        parsed.PreviewDonePath = args[++i];
                    }
                    else if (i + 1 < args.Length && !args[i + 1].StartsWith("-", StringComparison.Ordinal))
                    {
                        string outDir = args[++i];
                        parsed.Mode = CliMode.RenderPreview;
                        parsed.PreviewInitPath = Path.Combine(outDir, "preview_init.png");
                        parsed.PreviewDonePath = Path.Combine(outDir, "preview_done.png");
                    }
                    else { error = "После --render-preview укажите папку вывода."; return false; }
                }
                else if (a.StartsWith("--render-preview=", StringComparison.OrdinalIgnoreCase))
                {
                    string outDir = a.Substring("--render-preview=".Length);
                    parsed.Mode = CliMode.RenderPreview;
                    parsed.PreviewInitPath = Path.Combine(outDir, "preview_init.png");
                    parsed.PreviewDonePath = Path.Combine(outDir, "preview_done.png");
                }
                else { error = "Неизвестный параметр: " + a; return false; }
            }
            return true;
        }

        private static bool Eq(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }
        private static bool IsPng(string v) { return !string.IsNullOrEmpty(v) && v.EndsWith(".png", StringComparison.OrdinalIgnoreCase); }
    }

    internal sealed class BootstrapHookInfo
    {
        public string AssemblyName;
        public string Namespace;
        public string ClassName;
        public string MethodName;
        public int LoadTypes;
        public bool IsUnityClass;
    }

    internal sealed class ExtraPayloadFile
    {
        public string RelPath;
        public byte[] Data;
    }

    internal sealed class PayloadBundle
    {
        public int AppId;
        public string Version;
        public string DataDirName;
        public string DllFileName;
        public byte[] DllBytes;
        public BootstrapHookInfo Hook;
        public List<ExtraPayloadFile> ExtraFiles = new List<ExtraPayloadFile>();
    }

    internal static class PayloadLoader
    {
        public static PayloadBundle LoadEmbedded()
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream res = asm.GetManifestResourceStream(ModConfig.EmbeddedResourceName))
            {
                if (res == null) throw new InvalidOperationException("Встроенный пакет " + ModConfig.EmbeddedResourceName + " не найден.");
                using (GZipStream gz = new GZipStream(res, CompressionMode.Decompress))
                using (StreamReader sr = new StreamReader(gz, Encoding.UTF8))
                {
                    JavaScriptSerializer ser = new JavaScriptSerializer { MaxJsonLength = 64 * 1024 * 1024 };
                    Dictionary<string, object> doc = ser.Deserialize<Dictionary<string, object>>(sr.ReadToEnd());
                    if (doc == null || Convert.ToString(doc["schema"], CultureInfo.InvariantCulture) != "nima_ru_v1")
                    {
                        throw new InvalidDataException("Неподдерживаемая схема ru_payload.gz.");
                    }
                    Dictionary<string, object> h = (Dictionary<string, object>)doc["hook"];
                    PayloadBundle bundle = new PayloadBundle
                    {
                        AppId = Convert.ToInt32(doc["app_id"], CultureInfo.InvariantCulture),
                        Version = Convert.ToString(doc["version"], CultureInfo.InvariantCulture),
                        DataDirName = Convert.ToString(doc["data_dir_name"], CultureInfo.InvariantCulture),
                        DllFileName = Convert.ToString(doc["dll_file_name"], CultureInfo.InvariantCulture),
                        DllBytes = Convert.FromBase64String(Convert.ToString(doc["dll_base64"], CultureInfo.InvariantCulture)),
                        Hook = new BootstrapHookInfo
                        {
                            AssemblyName = Convert.ToString(h["assembly_name"], CultureInfo.InvariantCulture),
                            Namespace = Convert.ToString(h["namespace"], CultureInfo.InvariantCulture),
                            ClassName = Convert.ToString(h["class_name"], CultureInfo.InvariantCulture),
                            MethodName = Convert.ToString(h["method_name"], CultureInfo.InvariantCulture),
                            LoadTypes = h.ContainsKey("load_types") ? Convert.ToInt32(h["load_types"], CultureInfo.InvariantCulture) : 0,
                            IsUnityClass = h.ContainsKey("is_unity_class") && Convert.ToBoolean(h["is_unity_class"], CultureInfo.InvariantCulture)
                        }
                    };
                    if (doc.ContainsKey("files") && doc["files"] is ArrayList)
                    {
                        ArrayList files = (ArrayList)doc["files"];
                        foreach (object itemObj in files)
                        {
                            Dictionary<string, object> f = itemObj as Dictionary<string, object>;
                            if (f == null) continue;
                            bundle.ExtraFiles.Add(new ExtraPayloadFile
                            {
                                RelPath = Convert.ToString(f["rel_path"], CultureInfo.InvariantCulture),
                                Data = Convert.FromBase64String(Convert.ToString(f["base64"], CultureInfo.InvariantCulture))
                            });
                        }
                    }
                    return bundle;
                }
            }
        }
    }

    internal static class SteamDetector
    {
        private static readonly Regex VdfPathRegex = new Regex("\"path\"\\s+\"([^\"]+)\"", RegexOptions.Compiled | RegexOptions.IgnoreCase);
        private static readonly Regex AcfInstallDirRegex = new Regex("\"installdir\"\\s+\"([^\"]+)\"", RegexOptions.Compiled | RegexOptions.IgnoreCase);

        public static string DetectSteamRoot()
        {
            string[] regPaths = { @"HKEY_CURRENT_USER\Software\Valve\Steam", @"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam" };
            string[] valNames = { "SteamPath", "InstallPath" };
            foreach (string rp in regPaths)
            {
                foreach (string vn in valNames)
                {
                    try
                    {
                        string v = Registry.GetValue(rp, vn, null) as string;
                        if (!string.IsNullOrWhiteSpace(v))
                        {
                            string norm = v.Replace('/', '\\').TrimEnd('\\');
                            if (Directory.Exists(norm)) return norm;
                        }
                    }
                    catch { }
                }
            }
            string fallback = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "Steam");
            return Directory.Exists(fallback) ? fallback : null;
        }

        public static bool IsValidGameDir(string dir)
        {
            if (string.IsNullOrWhiteSpace(dir) || !Directory.Exists(dir)) return false;
            return File.Exists(Path.Combine(dir, ModConfig.GameExeName))
                && File.Exists(Path.Combine(Path.Combine(dir, ModConfig.DataDirName), "ScriptingAssemblies.json"));
        }

        public static string DetectGameDir(string explicitDir, string appBaseDir)
        {
            if (!string.IsNullOrWhiteSpace(explicitDir))
            {
                string trimmed = explicitDir.Trim().Trim('"');
                if (File.Exists(trimmed)) trimmed = Path.GetDirectoryName(trimmed);
                return IsValidGameDir(trimmed) ? Path.GetFullPath(trimmed) : null;
            }
            List<string> libs = new List<string>();
            string steamRoot = DetectSteamRoot();
            if (!string.IsNullOrEmpty(steamRoot))
            {
                libs.Add(steamRoot);
                string vdf = Path.Combine(steamRoot, @"steamapps\libraryfolders.vdf");
                if (File.Exists(vdf))
                {
                    foreach (Match m in VdfPathRegex.Matches(File.ReadAllText(vdf, Encoding.UTF8)))
                    {
                        libs.Add(m.Groups[1].Value.Replace(@"\\", @"\"));
                    }
                }
            }
            foreach (DriveInfo drv in DriveInfo.GetDrives())
            {
                if (drv.IsReady && drv.DriveType == DriveType.Fixed)
                {
                    libs.Add(Path.Combine(drv.RootDirectory.FullName, "SteamLibrary"));
                }
            }
            foreach (string lib in libs)
            {
                string steamApps = Path.Combine(lib, "steamapps");
                string acf = Path.Combine(steamApps, "appmanifest_" + ModConfig.TargetAppId.ToString(CultureInfo.InvariantCulture) + ".acf");
                if (File.Exists(acf))
                {
                    Match m = AcfInstallDirRegex.Match(File.ReadAllText(acf, Encoding.UTF8));
                    if (m.Success)
                    {
                        string cand = Path.Combine(Path.Combine(steamApps, "common"), m.Groups[1].Value);
                        if (IsValidGameDir(cand)) return Path.GetFullPath(cand);
                    }
                }
                string c1 = Path.Combine(Path.Combine(steamApps, "common"), ModConfig.DefaultGameFolderName);
                if (IsValidGameDir(c1)) return Path.GetFullPath(c1);
                string c2 = Path.Combine(Path.Combine(steamApps, "common"), ModConfig.AltGameFolderName);
                if (IsValidGameDir(c2)) return Path.GetFullPath(c2);
            }
            return IsValidGameDir(appBaseDir) ? Path.GetFullPath(appBaseDir) : null;
        }

        public static void AssertGameClosed()
        {
            string procName = Path.GetFileNameWithoutExtension(ModConfig.GameExeName);
            Process[] running = Process.GetProcessesByName(procName);
            if (running != null && running.Length > 0)
            {
                throw new InvalidOperationException("Игра " + ModConfig.GameTitle + " сейчас запущена. Закройте игру перед установкой или удалением русификатора.");
            }
        }
    }

    internal static class RuInstallerService
    {
        private const string BackupFolder = "ru_backup_orig";
        private const string ManifestFile = "ru_manifest.json";
        private const int UserAssemblyType = 16;
        private static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);

        public static string Sha256Bytes(byte[] data)
        {
            using (SHA256 sha = SHA256.Create())
            {
                byte[] hash = sha.ComputeHash(data);
                StringBuilder sb = new StringBuilder(64);
                for (int i = 0; i < hash.Length; i++) sb.Append(hash[i].ToString("x2", CultureInfo.InvariantCulture));
                return sb.ToString();
            }
        }

        public static bool IsInstalled(string gameDir, PayloadBundle payload)
        {
            if (payload == null || !SteamDetector.IsValidGameDir(gameDir)) return false;
            string mf = Path.Combine(Path.Combine(gameDir, BackupFolder), ManifestFile);
            string dll = Path.Combine(Path.Combine(Path.Combine(gameDir, payload.DataDirName), "Managed"), payload.DllFileName);
            string sa = Path.Combine(Path.Combine(gameDir, payload.DataDirName), "ScriptingAssemblies.json");
            if (!File.Exists(mf) || !File.Exists(dll) || !File.Exists(sa)) return false;
            try
            {
                return File.ReadAllText(sa, Utf8NoBom).IndexOf("\"" + payload.DllFileName + "\"", StringComparison.Ordinal) >= 0;
            }
            catch { return false; }
        }

        public static void Install(PayloadBundle payload, string gameDir, Action<string> log)
        {
            SteamDetector.AssertGameClosed();
            string backupRoot = Path.Combine(gameDir, BackupFolder);
            string mfPath = Path.Combine(backupRoot, ManifestFile);
            JavaScriptSerializer ser = new JavaScriptSerializer { MaxJsonLength = 32 * 1024 * 1024 };

            Dictionary<string, object> entries = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
            if (File.Exists(mfPath))
            {
                Dictionary<string, object> oldDoc = ser.Deserialize<Dictionary<string, object>>(File.ReadAllText(mfPath, Utf8NoBom));
                if (oldDoc != null && oldDoc.ContainsKey("entries") && oldDoc["entries"] is Dictionary<string, object>)
                {
                    entries = (Dictionary<string, object>)oldDoc["entries"];
                }
            }

            string saRel = payload.DataDirName + "/ScriptingAssemblies.json";
            string riRel = payload.DataDirName + "/RuntimeInitializeOnLoads.json";
            string dllRel = payload.DataDirName + "/Managed/" + payload.DllFileName;

            log("Проверяем файлы игры...");
            byte[] saBase = PrepareCleanSource(gameDir, backupRoot, entries, saRel);
            byte[] riBase = PrepareCleanSource(gameDir, backupRoot, entries, riRel);

            byte[] saPatched = Utf8NoBom.GetBytes(PatchScriptingAssemblies(Utf8NoBom.GetString(saBase), payload.DllFileName, true, ser));
            byte[] riPatched = Utf8NoBom.GetBytes(PatchRuntimeInit(Utf8NoBom.GetString(riBase), payload.Hook, true, ser));

            log("Устанавливаем перевод, 9 шрифтов и дневник...");
            WriteVerified(Path.Combine(gameDir, saRel.Replace('/', '\\')), saPatched);
            WriteVerified(Path.Combine(gameDir, riRel.Replace('/', '\\')), riPatched);
            WriteVerified(Path.Combine(gameDir, dllRel.Replace('/', '\\')), payload.DllBytes);

            List<string> installedFiles = new List<string> { dllRel };
            for (int i = 0; i < payload.ExtraFiles.Count; i++)
            {
                ExtraPayloadFile ef = payload.ExtraFiles[i];
                string rel = payload.DataDirName + "/" + ef.RelPath.TrimStart('/');
                WriteVerified(Path.Combine(gameDir, rel.Replace('/', '\\')), ef.Data);
                installedFiles.Add(rel);
            }

            entries[saRel] = MakeEntry(Sha256Bytes(saBase), Sha256Bytes(saPatched));
            entries[riRel] = MakeEntry(Sha256Bytes(riBase), Sha256Bytes(riPatched));

            Directory.CreateDirectory(backupRoot);
            Dictionary<string, object> newDoc = new Dictionary<string, object>
            {
                { "app_id", payload.AppId },
                { "version", payload.Version },
                { "dll_file", payload.DllFileName },
                { "hook", new Dictionary<string, object> {
                    { "assembly_name", payload.Hook.AssemblyName },
                    { "namespace", payload.Hook.Namespace },
                    { "class_name", payload.Hook.ClassName },
                    { "method_name", payload.Hook.MethodName }
                }},
                { "installed_files", installedFiles.ToArray() },
                { "entries", entries }
            };
            File.WriteAllText(mfPath, ser.Serialize(newDoc), Utf8NoBom);
            log("Готово: русификатор v" + payload.Version + " установлен. Запускайте Am I Nima.");
        }

        public static int Uninstall(string gameDir, PayloadBundle payload, Action<string> log)
        {
            SteamDetector.AssertGameClosed();
            string backupRoot = Path.Combine(gameDir, BackupFolder);
            string mfPath = Path.Combine(backupRoot, ManifestFile);
            if (!File.Exists(mfPath))
            {
                throw new InvalidOperationException("Резервная копия русификатора не найдена. Русификатор уже удалён.");
            }

            JavaScriptSerializer ser = new JavaScriptSerializer { MaxJsonLength = 32 * 1024 * 1024 };
            Dictionary<string, object> doc = ser.Deserialize<Dictionary<string, object>>(File.ReadAllText(mfPath, Utf8NoBom));
            Dictionary<string, object> entries = (Dictionary<string, object>)doc["entries"];
            string dllName = payload != null ? payload.DllFileName : Convert.ToString(doc["dll_file"], CultureInfo.InvariantCulture);
            BootstrapHookInfo hook = payload != null ? payload.Hook : new BootstrapHookInfo
            {
                AssemblyName = "NeoLoc.AmINima",
                Namespace = "NeoLoc.AmINima",
                ClassName = "RussianLocBootstrap",
                MethodName = "Init"
            };

            int restored = 0;
            foreach (KeyValuePair<string, object> kv in entries)
            {
                Dictionary<string, object> item = (Dictionary<string, object>)kv.Value;
                string livePath = Path.Combine(gameDir, kv.Key.Replace('/', '\\'));
                if (!File.Exists(livePath)) continue;
                string bakPath = Path.Combine(backupRoot, kv.Key.Replace('/', '\\'));
                string patchedSha = Convert.ToString(item["patched_sha256"], CultureInfo.InvariantCulture);
                string origSha = Convert.ToString(item["orig_sha256"], CultureInfo.InvariantCulture);
                byte[] liveBytes = File.ReadAllBytes(livePath);

                if (File.Exists(bakPath) && string.Equals(Sha256Bytes(liveBytes), patchedSha, StringComparison.OrdinalIgnoreCase))
                {
                    byte[] bakBytes = File.ReadAllBytes(bakPath);
                    if (string.Equals(Sha256Bytes(bakBytes), origSha, StringComparison.OrdinalIgnoreCase))
                    {
                        WriteVerified(livePath, bakBytes);
                        restored++;
                        continue;
                    }
                }
                // Coexistence & anti-downgrade: surgically strip ONLY our entry
                string raw = Utf8NoBom.GetString(liveBytes);
                string cleaned = kv.Key.EndsWith("ScriptingAssemblies.json", StringComparison.OrdinalIgnoreCase)
                    ? PatchScriptingAssemblies(raw, dllName, false, ser)
                    : PatchRuntimeInit(raw, hook, false, ser);
                WriteVerified(livePath, Utf8NoBom.GetBytes(cleaned));
                restored++;
            }

            if (doc.ContainsKey("installed_files") && doc["installed_files"] is ArrayList)
            {
                foreach (object fObj in (ArrayList)doc["installed_files"])
                {
                    string rel = Convert.ToString(fObj, CultureInfo.InvariantCulture);
                    if (string.IsNullOrEmpty(rel)) continue;
                    string full = Path.Combine(gameDir, rel.Replace('/', '\\'));
                    if (File.Exists(full)) File.Delete(full);
                }
            }
            string locDir = Path.Combine(Path.Combine(Path.Combine(gameDir, ModConfig.DataDirName), "StreamingAssets"), "NeoLocRU");
            if (Directory.Exists(locDir)) Directory.Delete(locDir, true);
            if (Directory.Exists(backupRoot)) Directory.Delete(backupRoot, true);
            log("Готово: русификатор удалён, оригинальные файлы возвращены (" + restored + "). Ваши сохранения на месте.");
            return restored;
        }

        private static Dictionary<string, object> MakeEntry(string origSha, string patchedSha)
        {
            return new Dictionary<string, object> { { "orig_sha256", origSha }, { "patched_sha256", patchedSha } };
        }

        private static byte[] PrepareCleanSource(string gameDir, string backupRoot, Dictionary<string, object> entries, string relKey)
        {
            string livePath = Path.Combine(gameDir, relKey.Replace('/', '\\'));
            byte[] liveBytes = File.ReadAllBytes(livePath);
            string liveSha = Sha256Bytes(liveBytes);
            string bakPath = Path.Combine(backupRoot, relKey.Replace('/', '\\'));

            if (entries.ContainsKey(relKey) && File.Exists(bakPath))
            {
                Dictionary<string, object> ex = (Dictionary<string, object>)entries[relKey];
                byte[] bakBytes = File.ReadAllBytes(bakPath);
                string bakSha = Sha256Bytes(bakBytes);
                string origSha = Convert.ToString(ex["orig_sha256"], CultureInfo.InvariantCulture);
                string patchedSha = Convert.ToString(ex["patched_sha256"], CultureInfo.InvariantCulture);
                if (string.Equals(bakSha, origSha, StringComparison.OrdinalIgnoreCase)
                    && (string.Equals(liveSha, bakSha, StringComparison.OrdinalIgnoreCase)
                        || string.Equals(liveSha, patchedSha, StringComparison.OrdinalIgnoreCase)))
                {
                    return bakBytes;
                }
            }
            WriteVerified(bakPath, liveBytes);
            return liveBytes;
        }

        private static void WriteVerified(string path, byte[] data)
        {
            string dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            File.WriteAllBytes(path, data);
            if (!string.Equals(Sha256Bytes(File.ReadAllBytes(path)), Sha256Bytes(data), StringComparison.OrdinalIgnoreCase))
            {
                throw new IOException("Не удалось проверить целостность записанного файла: " + path);
            }
        }

        private static string PatchScriptingAssemblies(string rawJson, string dllName, bool add, JavaScriptSerializer ser)
        {
            Dictionary<string, object> doc = ser.Deserialize<Dictionary<string, object>>(rawJson);
            ArrayList names = new ArrayList((ICollection)doc["names"]);
            ArrayList types = new ArrayList((ICollection)doc["types"]);
            ArrayList outNames = new ArrayList();
            ArrayList outTypes = new ArrayList();
            for (int i = 0; i < names.Count; i++)
            {
                if (string.Equals(Convert.ToString(names[i], CultureInfo.InvariantCulture), dllName, StringComparison.Ordinal))
                {
                    continue;
                }
                outNames.Add(names[i]);
                if (i < types.Count) outTypes.Add(types[i]);
            }
            if (add)
            {
                outNames.Add(dllName);
                outTypes.Add(UserAssemblyType);
            }
            doc["names"] = outNames;
            doc["types"] = outTypes;
            return ser.Serialize(doc);
        }

        private static string PatchRuntimeInit(string rawJson, BootstrapHookInfo hook, bool add, JavaScriptSerializer ser)
        {
            Dictionary<string, object> doc = ser.Deserialize<Dictionary<string, object>>(rawJson);
            ArrayList root = new ArrayList((ICollection)doc["root"]);
            ArrayList filtered = new ArrayList();
            foreach (object itemObj in root)
            {
                Dictionary<string, object> item = itemObj as Dictionary<string, object>;
                if (item != null
                    && Convert.ToString(item["assemblyName"], CultureInfo.InvariantCulture) == hook.AssemblyName
                    && Convert.ToString(item["className"], CultureInfo.InvariantCulture) == hook.ClassName
                    && Convert.ToString(item["methodName"], CultureInfo.InvariantCulture) == hook.MethodName)
                {
                    continue;
                }
                filtered.Add(itemObj);
            }
            if (add)
            {
                filtered.Add(new Dictionary<string, object>
                {
                    { "assemblyName", hook.AssemblyName },
                    { "nameSpace", hook.Namespace },
                    { "className", hook.ClassName },
                    { "methodName", hook.MethodName },
                    { "loadTypes", hook.LoadTypes },
                    { "isUnityClass", hook.IsUnityClass }
                });
            }
            doc["root"] = filtered;
            return ser.Serialize(doc);
        }
    }

    internal sealed class SetupForm : Form
    {
        private readonly PayloadBundle _payload;
        private readonly float _scale;
        private readonly SkinSpec _skin;
        private Image _bannerImg;
        private Image _logoImg;
        private PrivateFontCollection _embeddedFontCollection;
        private FontFamily _embeddedFontFamily;
        private Icon _winIcon;
        private string _statusBadgeText = string.Empty;
        private Color _statusBadgeFg;
        private Color _statusBadgeBg;
        private Color _statusBadgeBorder;
        private string _statusRibbonText = "Готов к установке русификатора.";
        private bool _installSucceeded;
        private Font _fontBrand, _fontBadge, _fontSub, _fontSection, _fontBody, _fontSmall, _fontPrimaryBtn, _fontSecondaryBtn, _fontLog;
        private Rectangle _headerRect, _pathCardRect, _pathInputRect, _statusRibbonRect, _logCardRect;
        private TextBox _pathBox, _logBox;
        private SkinnedButton _browseBtn, _installBtn, _uninstallBtn, _detailsBtn, _boostyLinkBtn, _siteLinkBtn, _githubLinkBtn, _telegramLinkBtn;
        private bool _detailsOpen;

        public SetupForm(PayloadBundle payload, string initialGameDir)
        {
            _payload = payload;
            _skin = ModConfig.CreateSkin();
            _statusBadgeFg = _skin.TextMuted;
            _statusBadgeBg = _skin.RecessedBg;
            _statusBadgeBorder = _skin.Border;
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
            AutoScaleMode = AutoScaleMode.None;
            _scale = DetectDpiScale(this);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = _skin.BgDeep;
            ForeColor = _skin.TextPrimary;
            Text = ModConfig.GameTitle + " - Русификатор v" + GetVersionText();
            ClientSize = new Size(S(728), S(388));
            _bannerImg = SkinResources.LoadEmbeddedImage(SkinResources.BannerResourceName);
            _logoImg = SkinResources.LoadEmbeddedImage(SkinResources.LogoResourceName);
            _embeddedFontFamily = SkinResources.LoadEmbeddedFontFamily(SkinResources.TitleFontResourceName, out _embeddedFontCollection);
            _winIcon = SkinResources.TryExtractExeIcon();
            if (_winIcon != null) Icon = _winIcon;
            InitFonts();
            BuildControls();
            SetDetailsOpen(false);
            if (!string.IsNullOrEmpty(initialGameDir)) _pathBox.Text = initialGameDir;
            AppendLog("Перевод сделан с помощью нейросети и проверен в игре.");
            AppendLog("Вернуть оригинальный язык и файлы можно кнопкой «Удалить русификатор».");
            RefreshUiState();
            ActiveControl = _installBtn.Enabled ? (Control)_installBtn : _pathBox;
        }

        private string GetVersionText() { return (_payload != null && !string.IsNullOrEmpty(_payload.Version)) ? _payload.Version : ModConfig.ModVersion; }
        private int S(int px) { return (int)Math.Round(px * _scale); }

        public void PreparePreviewSamplePath()
        {
            if (string.IsNullOrWhiteSpace(_pathBox.Text)) _pathBox.Text = @"C:\Program Files (x86)\Steam\steamapps\common\" + ModConfig.DefaultGameFolderName;
            _installSucceeded = false;
            _statusBadgeText = "Готово к установке";
            _statusBadgeFg = _skin.TextPrimary;
            _statusBadgeBg = _skin.CardSurface;
            _statusBadgeBorder = _skin.Border;
            _statusRibbonText = "Папка игры найдена. Нажмите «Установить русификатор».";
            _installBtn.Text = "Установить русификатор";
            _installBtn.Enabled = true;
            _uninstallBtn.Enabled = false;
            _boostyLinkBtn.Kind = SkinButtonKind.SubtleLink;
            _boostyLinkBtn.Text = "Boosty (патчи и заказ игр)";
            _boostyLinkBtn.Invalidate();
            Invalidate();
        }

        public void ApplyInstallSuccessVisualState()
        {
            _installSucceeded = true;
            _statusBadgeText = "Установлено";
            _statusBadgeFg = _skin.SuccessFg;
            _statusBadgeBg = _skin.SuccessBg;
            _statusBadgeBorder = _skin.SuccessBorder;
            _statusRibbonText = "Готово! Русификатор установлен. В игре включится русский язык.";
            _installBtn.Text = "Обновить русификатор";
            _installBtn.Enabled = true;
            _uninstallBtn.Enabled = true;
            _boostyLinkBtn.Kind = SkinButtonKind.BoostyHighlight;
            _boostyLinkBtn.Text = "Boosty · патчи и бонусы";
            _boostyLinkBtn.Invalidate();
            Invalidate();
        }

        private static float DetectDpiScale(Control ctrl)
        {
            try { using (Graphics g = ctrl.CreateGraphics()) { float s = g.DpiX / 96f; return s < 1f ? 1f : (s > 2.5f ? 2.5f : s); } }
            catch { return 1f; }
        }

        private void InitFonts()
        {
            _fontBrand = SkinResources.CreateHeadingFont(_embeddedFontFamily, "Segoe UI", S(24), FontStyle.Bold);
            _fontBadge = new Font("Segoe UI", S(11), FontStyle.Bold, GraphicsUnit.Pixel);
            _fontSub = new Font("Segoe UI", S(12), FontStyle.Regular, GraphicsUnit.Pixel);
            _fontSection = new Font("Segoe UI", S(11), FontStyle.Bold, GraphicsUnit.Pixel);
            _fontBody = new Font("Segoe UI", S(13), FontStyle.Regular, GraphicsUnit.Pixel);
            _fontSmall = new Font("Segoe UI", S(11), FontStyle.Regular, GraphicsUnit.Pixel);
            _fontPrimaryBtn = new Font("Segoe UI", S(13), FontStyle.Bold, GraphicsUnit.Pixel);
            _fontSecondaryBtn = new Font("Segoe UI", S(13), FontStyle.Bold, GraphicsUnit.Pixel);
            _fontLog = new Font("Consolas", S(12), FontStyle.Regular, GraphicsUnit.Pixel);
        }

        private void BuildControls()
        {
            int pad = S(20);
            int contentW = ClientSize.Width - pad * 2;
            _headerRect = new Rectangle(pad, S(16), contentW, S(128));
            _pathCardRect = new Rectangle(pad, S(156), contentW, S(82));
            int browseW = S(114);
            int inputX = _pathCardRect.X + S(16);
            int inputY = _pathCardRect.Y + S(33);
            int inputH = S(36);
            int inputW = _pathCardRect.Width - S(32) - browseW - S(10);
            _pathInputRect = new Rectangle(inputX, inputY, inputW, inputH);

            _pathBox = new TextBox { Multiline = true, WordWrap = false, AcceptsReturn = false, BorderStyle = BorderStyle.None, BackColor = _skin.RecessedBg, ForeColor = _skin.TextPrimary, Font = _fontBody };
            int lineH = _fontBody.Height + S(2);
            _pathBox.Bounds = new Rectangle(inputX + S(10), inputY + Math.Max(S(4), (inputH - lineH) / 2), inputW - S(20), lineH);
            _pathBox.TextChanged += delegate { RefreshUiState(); };
            Controls.Add(_pathBox);

            _browseBtn = new SkinnedButton { Spec = _skin, Kind = SkinButtonKind.Secondary, Text = "Обзор...", Font = _fontSecondaryBtn, CornerRadius = S(6), Bounds = new Rectangle(inputX + inputW + S(10), inputY, browseW, inputH) };
            _browseBtn.Click += OnBrowse;
            Controls.Add(_browseBtn);

            int btnY = S(250), btnH = S(44), gap = S(12), uninstallW = S(240), installW = contentW - uninstallW - gap;
            _installBtn = new SkinnedButton { Spec = _skin, Kind = SkinButtonKind.Primary, Text = "Установить русификатор", Font = _fontPrimaryBtn, CornerRadius = S(6), Bounds = new Rectangle(pad, btnY, installW, btnH) };
            _installBtn.Click += OnInstallClick;
            Controls.Add(_installBtn);

            _uninstallBtn = new SkinnedButton { Spec = _skin, Kind = SkinButtonKind.Secondary, Text = "Удалить русификатор", Font = _fontSecondaryBtn, CornerRadius = S(6), Bounds = new Rectangle(pad + installW + gap, btnY, uninstallW, btnH) };
            _uninstallBtn.Click += OnUninstallClick;
            Controls.Add(_uninstallBtn);

            _statusRibbonRect = new Rectangle(pad, S(304), contentW, S(28));

            int barY = S(342), barH = S(30), detailsW = S(144), linkGap = S(8), tgW = S(82), ghW = S(72), siteW = S(86), boostyW = S(220);
            int rightEdge = ClientSize.Width - pad;
            int tgX = rightEdge - tgW;
            int ghX = tgX - linkGap - ghW;
            int siteX = ghX - linkGap - siteW;
            int boostyX = siteX - linkGap - boostyW;

            _detailsBtn = new SkinnedButton { Spec = _skin, Kind = SkinButtonKind.SubtleLink, Font = _fontSecondaryBtn, CornerRadius = S(5), Bounds = new Rectangle(pad, barY, detailsW, barH) };
            _detailsBtn.Click += delegate { SetDetailsOpen(!_detailsOpen); };
            Controls.Add(_detailsBtn);

            _boostyLinkBtn = new SkinnedButton { Spec = _skin, Kind = SkinButtonKind.SubtleLink, Text = "Boosty (патчи и заказ игр)", Font = _fontSmall, CornerRadius = S(5), Bounds = new Rectangle(boostyX, barY, boostyW, barH) };
            _boostyLinkBtn.Click += delegate { OpenUrl(ModConfig.BuildBoostyUrl()); };
            Controls.Add(_boostyLinkBtn);

            _siteLinkBtn = new SkinnedButton { Spec = _skin, Kind = SkinButtonKind.SubtleLink, Text = "Все игры", Font = _fontSmall, CornerRadius = S(5), Bounds = new Rectangle(siteX, barY, siteW, barH) };
            _siteLinkBtn.Click += delegate { OpenUrl(ModConfig.BuildCatalogUrl()); };
            Controls.Add(_siteLinkBtn);

            _githubLinkBtn = new SkinnedButton { Spec = _skin, Kind = SkinButtonKind.SubtleLink, Text = "GitHub", Font = _fontSmall, CornerRadius = S(5), Bounds = new Rectangle(ghX, barY, ghW, barH) };
            _githubLinkBtn.Click += delegate { OpenUrl(ModConfig.GithubUrl); };
            Controls.Add(_githubLinkBtn);

            _telegramLinkBtn = new SkinnedButton { Spec = _skin, Kind = SkinButtonKind.SubtleLink, Text = "Telegram", Font = _fontSmall, CornerRadius = S(5), Bounds = new Rectangle(tgX, barY, tgW, barH) };
            _telegramLinkBtn.Click += delegate { OpenUrl(ModConfig.GetTelegramUrl()); };
            Controls.Add(_telegramLinkBtn);

            _logCardRect = new Rectangle(pad, S(384), contentW, S(96));
            _logBox = new TextBox { Multiline = true, ReadOnly = true, BorderStyle = BorderStyle.None, ScrollBars = ScrollBars.Vertical, BackColor = _skin.RecessedBg, ForeColor = _skin.TextPrimary, Font = _fontLog, Location = new Point(_logCardRect.X + S(16), _logCardRect.Y + S(33)), Size = new Size(_logCardRect.Width - S(32), _logCardRect.Height - S(46)) };
            Controls.Add(_logBox);
        }

        private void SetDetailsOpen(bool open)
        {
            _detailsOpen = open;
            _detailsBtn.Text = open ? "Скрыть журнал" : "Подробности";
            _logBox.Visible = open;
            ClientSize = new Size(ClientSize.Width, S(open ? 500 : 388));
            Invalidate();
        }

        private void OnBrowse(object sender, EventArgs e)
        {
            using (FolderBrowserDialog dlg = new FolderBrowserDialog { Description = "Выберите папку с игрой " + ModConfig.GameTitle, ShowNewFolderButton = false })
            {
                if (!string.IsNullOrWhiteSpace(_pathBox.Text) && Directory.Exists(_pathBox.Text)) dlg.SelectedPath = _pathBox.Text;
                if (dlg.ShowDialog(this) == DialogResult.OK) _pathBox.Text = dlg.SelectedPath;
            }
        }

        private void OnInstallClick(object sender, EventArgs e)
        {
            if (_payload == null) return;
            try { RuInstallerService.Install(_payload, (_pathBox.Text ?? string.Empty).Trim(), AppendLog); ApplyInstallSuccessVisualState(); }
            catch (Exception ex) { AppendLog("Ошибка: " + ex.Message); MessageBox.Show(this, ex.Message, ModConfig.GameTitle, MessageBoxButtons.OK, MessageBoxIcon.Error); }
        }

        private void OnUninstallClick(object sender, EventArgs e)
        {
            try
            {
                RuInstallerService.Uninstall((_pathBox.Text ?? string.Empty).Trim(), _payload, AppendLog);
                _installSucceeded = false;
                _boostyLinkBtn.Kind = SkinButtonKind.SubtleLink;
                _boostyLinkBtn.Text = "Boosty (патчи и заказ игр)";
                _boostyLinkBtn.Invalidate();
                _statusRibbonText = "Русификатор удалён. Сохранения и оригинальные файлы на месте.";
                RefreshUiState();
            }
            catch (Exception ex) { AppendLog("Ошибка: " + ex.Message); MessageBox.Show(this, ex.Message, ModConfig.GameTitle, MessageBoxButtons.OK, MessageBoxIcon.Error); }
        }

        private void RefreshUiState()
        {
            string dir = (_pathBox.Text ?? string.Empty).Trim();
            bool valid = SteamDetector.IsValidGameDir(dir);
            bool installed = valid && RuInstallerService.IsInstalled(dir, _payload);
            if (!valid)
            {
                _statusBadgeText = "Укажите папку игры";
                _statusBadgeFg = _skin.WarnFg; _statusBadgeBg = _skin.WarnBg; _statusBadgeBorder = _skin.WarnBorder;
                if (!_installSucceeded) _statusRibbonText = "Выберите папку с игрой кнопкой «Обзор...».";
                _installBtn.Text = "Установить русификатор"; _installBtn.Enabled = false; _uninstallBtn.Enabled = false;
            }
            else if (installed)
            {
                _statusBadgeText = "Установлено";
                _statusBadgeFg = _skin.SuccessFg; _statusBadgeBg = _skin.SuccessBg; _statusBadgeBorder = _skin.SuccessBorder;
                if (!_installSucceeded) _statusRibbonText = "Русификатор уже установлен. Можно обновить или удалить.";
                _installBtn.Text = "Обновить русификатор"; _installBtn.Enabled = true; _uninstallBtn.Enabled = true;
            }
            else
            {
                _statusBadgeText = "Готово к установке";
                _statusBadgeFg = _skin.TextPrimary; _statusBadgeBg = _skin.CardSurface; _statusBadgeBorder = _skin.Border;
                if (!_installSucceeded) _statusRibbonText = "Папка игры найдена. Сохранения не затрагиваются.";
                _installBtn.Text = "Установить русификатор"; _installBtn.Enabled = true; _uninstallBtn.Enabled = false;
            }
            Invalidate();
        }

        private void AppendLog(string line)
        {
            if (!_detailsOpen && line.StartsWith("Ошибка", StringComparison.OrdinalIgnoreCase)) SetDetailsOpen(true);
            if (_logBox.TextLength > 0) _logBox.AppendText(Environment.NewLine);
            _logBox.AppendText(line);
        }

        private static void OpenUrl(string url)
        {
            try { if (!string.IsNullOrWhiteSpace(url)) Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); } catch { }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            SkinPainter.DrawWindowBackdrop(g, ClientRectangle, _skin);
            SkinPainter.DrawHeroBanner(g, _headerRect, _bannerImg, _logoImg, _skin, ModConfig.GameTitleUpper, "v" + GetVersionText(), ModConfig.SubtitleText, _statusBadgeText, _statusBadgeFg, _statusBadgeBg, _statusBadgeBorder, _fontBrand, _fontBadge, _fontSub, _scale);
            SkinPainter.DrawCard(g, _pathCardRect, _skin, S(8));
            SkinPainter.DrawCrispText(g, "ПАПКА С ИГРОЙ", _fontSection, new Rectangle(_pathCardRect.X + S(16), _pathCardRect.Y + S(8), _pathCardRect.Width - S(32), S(20)), _skin.TextMuted, StringAlignment.Near);
            SkinPainter.DrawInputFrame(g, _pathInputRect, _skin, S(5));
            SkinPainter.DrawStatusRibbon(g, _statusRibbonRect, _skin, _installSucceeded, _statusRibbonText, _fontSub, _scale);
            if (_detailsOpen)
            {
                SkinPainter.DrawCard(g, _logCardRect, _skin, S(8));
                SkinPainter.DrawCrispText(g, "ЖУРНАЛ ОПЕРАЦИЙ", _fontSection, new Rectangle(_logCardRect.X + S(16), _logCardRect.Y + S(7), _logCardRect.Width - S(32), S(18)), _skin.TextMuted, StringAlignment.Near);
                SkinPainter.DrawInputFrame(g, new Rectangle(_logCardRect.X + S(12), _logCardRect.Y + S(28), _logCardRect.Width - S(24), _logCardRect.Height - S(38)), _skin, S(5));
            }
        }
    }

    internal static class Program
    {
        [DllImport("user32.dll")] private static extern bool SetProcessDPIAware();
        [DllImport("kernel32.dll")] private static extern bool AttachConsole(int dwProcessId);
        [DllImport("kernel32.dll")] private static extern IntPtr GetStdHandle(int nStdHandle);

        private static void ConfigureCliStreams()
        {
            try { if (GetStdHandle(-11) == IntPtr.Zero) AttachConsole(-1); } catch { }
            UTF8Encoding utf8 = new UTF8Encoding(false);
            try { Console.OutputEncoding = utf8; } catch { }
            try { Stream s = Console.OpenStandardOutput(); if (s != null && s != Stream.Null) Console.SetOut(new StreamWriter(s, utf8) { AutoFlush = true }); } catch { }
            try { Stream s = Console.OpenStandardError(); if (s != null && s != Stream.Null) Console.SetError(new StreamWriter(s, utf8) { AutoFlush = true }); } catch { }
        }

        [STAThread]
        private static int Main(string[] args)
        {
            string appBaseDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');
            CliArgs cli;
            string err;
            if (!CliArgs.TryParse(args, out cli, out err)) { ConfigureCliStreams(); Console.Error.WriteLine(err); return 1; }
            if (cli.Help) { ConfigureCliStreams(); Console.WriteLine(ModConfig.SetupExeName + " [--status | --install | --uninstall | --render-preview <dir>] [--game-dir <path>]"); return 0; }
            if (cli.Mode == CliMode.RenderPreview)
            {
                try { SetProcessDPIAware(); } catch { }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                PayloadBundle p = null; try { p = PayloadLoader.LoadEmbedded(); } catch { }
                using (SetupForm preview = new SetupForm(p, cli.GameDir))
                {
                    preview.PreparePreviewSamplePath();
                    PreviewRenderer.RenderFormToPng(preview, cli.PreviewInitPath);
                    preview.ApplyInstallSuccessVisualState();
                    PreviewRenderer.RenderFormToPng(preview, cli.PreviewDonePath);
                }
                return 0;
            }
            PayloadBundle payload = PayloadLoader.LoadEmbedded();
            string detectedDir = SteamDetector.DetectGameDir(cli.GameDir, appBaseDir);
            if (cli.Mode != CliMode.Gui)
            {
                ConfigureCliStreams();
                if (cli.Mode == CliMode.Status)
                {
                    bool valid = SteamDetector.IsValidGameDir(detectedDir);
                    Console.WriteLine("Version: " + payload.Version);
                    Console.WriteLine("GameDir: " + (valid ? detectedDir : "NOT_FOUND"));
                    Console.WriteLine("Installed: " + (valid && RuInstallerService.IsInstalled(detectedDir, payload) ? "true" : "false"));
                    return valid ? 0 : 2;
                }
                if (!SteamDetector.IsValidGameDir(detectedDir)) { Console.Error.WriteLine("Папка игры не найдена. Передайте --game-dir."); return 2; }
                try
                {
                    if (cli.Mode == CliMode.Install) RuInstallerService.Install(payload, detectedDir, Console.WriteLine);
                    else if (cli.Mode == CliMode.Uninstall) RuInstallerService.Uninstall(detectedDir, payload, Console.WriteLine);
                    return 0;
                }
                catch (Exception ex) { Console.Error.WriteLine("ОШИБКА: " + ex.Message); return 1; }
            }
            try { SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            using (SetupForm form = new SetupForm(payload, detectedDir)) { Application.Run(form); }
            return 0;
        }
    }
}
