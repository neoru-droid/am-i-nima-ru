using System;
using System.Collections.Generic;
using System.Text;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace NeoLoc.AmINima
{
    /// <summary>
    /// Repairs NaN/Infinity RectTransform.anchoredPosition values shipped in Am I Nima v1.0.24
    /// (258 broken entries in Title scene under Settings and Game Scene Loader).
    /// Strictly a no-op when all RectTransforms hold finite coordinates.
    /// </summary>
    internal static class TitleRectSanitizer
    {
        private static readonly Dictionary<string, float> KnownTitleAnchoredY =
            new Dictionary<string, float>(StringComparer.Ordinal)
            {
                { "Game Scene Loader/Canvas/Black Fade Out (Disable)/Text Loading", -435.7f },
                { "Settings/Container/Pause menu/Tab Buttons Layout Group", 42.964f },
                { "Settings/Container/Pause menu/Tab Buttons Layout Group/Line - Separator", -6.0f },
                { "Settings/Container/Pause menu/Tab Buttons Layout Group/UI Button Tab - Audio", -117.0f },
                { "Settings/Container/Pause menu/Tab Buttons Layout Group/UI Button Tab - Debug", -159.0f },
                { "Settings/Container/Pause menu/Tab Buttons Layout Group/UI Button Tab - Display", -75.0f },
                { "Settings/Container/Pause menu/Tabs Container", 53.6526f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Ambience Volume/Slider/Background", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Ambience Volume/Slider/Background Deco bottom", 8.4621f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Ambience Volume/Slider/Background Deco top", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Ambience Volume/Slider/Fill Area", 0.151f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Dialogue Volume/Slider/Background", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Dialogue Volume/Slider/Background Deco bottom", 8.4621f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Dialogue Volume/Slider/Background Deco top", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Dialogue Volume/Slider/Fill Area", 0.151f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Effects Volume/Slider/Background", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Effects Volume/Slider/Background Deco bottom", 8.4621f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Effects Volume/Slider/Background Deco top", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Effects Volume/Slider/Fill Area", 0.151f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Master Volume/Slider/Background", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Master Volume/Slider/Background Deco bottom", 8.4621f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Master Volume/Slider/Background Deco top", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Master Volume/Slider/Fill Area", 0.151f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Music Volume/Slider/Background", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Music Volume/Slider/Background Deco bottom", 8.4621f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Music Volume/Slider/Background Deco top", -8.1601f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Audio/Viewport/Content/Slider - Music Volume/Slider/Fill Area", 0.151f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Debug/Viewport/Content/Button - Delete Player Pref/Text (TMP) Button Pressed Feedback (Alpha 0)", 6.7f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Debug/Viewport/Content/Button - Delete Shared Data/Text (TMP) Button Pressed Feedback (Alpha 0)", 6.7f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Debug/Viewport/Content/Button - Open Save Folder", -54.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Debug/Viewport/Content/Button - Open Save Folder/Text (TMP) Button Pressed Feedback (Alpha 0)", 6.7f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Debug/Viewport/Content/Text Infobox - Debug Mode", -117.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Debug/Viewport/Content/Toggle - Debug Mode", -138.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Anti Alising", -180.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Anti Alising/Dropdown/Template", 2.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Anti Alising/Dropdown/Template/Viewport/Content/Item/Item Label", -0.5f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - FPS Limit", -138.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - FPS Limit/Dropdown/Template", 2.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - FPS Limit/Dropdown/Template/Viewport/Content/Item/Item Label", -0.5f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Language", -12.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Language/Dropdown/Template", 2.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Language/Dropdown/Template/Viewport/Content/Item/Item Label", -0.5f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Resolution", -54.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Resolution/Dropdown/Template", 2.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Resolution/Dropdown/Template/Viewport/Content/Item/Item Label", -0.5f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Screen Mode", -12.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Screen Mode/Dropdown/Template", 2.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Dropdown - Screen Mode/Dropdown/Template/Viewport/Content/Item/Item Label", -0.5f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Display/Viewport/Content/Toggle - VSYNC", -96.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Gameplay/Viewport/Content/Dropdown - Text Speed/Dropdown/Template", 2.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Gameplay/Viewport/Content/Dropdown - Text Speed/Dropdown/Template/Viewport/Content/Item/Item Label", -0.5f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Gameplay/Viewport/Content/Toggle - Always Show Skip Button", -96.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Gameplay/Viewport/Content/Toggle - Skip Unseen", -138.0f },
                { "Settings/Container/Pause menu/Tabs Container/Tab - Gameplay/Viewport/Content/Toggle - Skip after choice", -180.0f },
                { "Settings/Container/Pause menu/Text Title", -63.6f },
            };

        private static bool IsNonFinite(float v)
        {
            return float.IsNaN(v) || float.IsInfinity(v);
        }

        private static string GetHierarchyPath(Transform tr)
        {
            List<string> parts = new List<string>(12);
            Transform cur = tr;
            while (cur != null)
            {
                parts.Add(cur.name);
                cur = cur.parent;
            }
            StringBuilder sb = new StringBuilder(128);
            for (int i = parts.Count - 1; i >= 0; i--)
            {
                if (sb.Length > 0) sb.Append('/');
                sb.Append(parts[i]);
            }
            return sb.ToString();
        }

        internal static int SanitizeActiveScene()
        {
            int repaired = 0;
            try
            {
                RectTransform[] all = Resources.FindObjectsOfTypeAll<RectTransform>();
                if (all == null || all.Length == 0) return 0;

                for (int i = 0; i < all.Length; i++)
                {
                    RectTransform rt = all[i];
                    if (rt == null || rt.gameObject == null) continue;
                    Scene sc = rt.gameObject.scene;
                    if (!sc.IsValid()) continue;

                    Vector2 ap = rt.anchoredPosition;
                    bool badX = IsNonFinite(ap.x);
                    bool badY = IsNonFinite(ap.y);
                    if (!badX && !badY) continue;

                    float newX = badX ? 0f : ap.x;
                    float newY = ap.y;
                    if (badY)
                    {
                        float knownY;
                        string path = GetHierarchyPath(rt);
                        newY = KnownTitleAnchoredY.TryGetValue(path, out knownY) ? knownY : 0f;
                    }
                    rt.anchoredPosition = new Vector2(newX, newY);
                    repaired++;
                }

                if (repaired > 0)
                {
                    Canvas.ForceUpdateCanvases();
                    Debug.Log("[NeoLoc.AmINima] Repaired non-finite RectTransforms: count=" + repaired);
                }
            }
            catch (Exception ex)
            {
                Debug.LogWarning("[NeoLoc.AmINima] TitleRectSanitizer error: " + ex.Message);
            }
            return repaired;
        }
    }
}
