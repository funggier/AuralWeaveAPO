using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace AuralWeaveAPO.Desktop;

internal sealed record EndpointDevice(string Id, string Name, string Direction, bool Active)
{
    public string DisplayName => $"{Name}  [{Direction}]";
    public string RegistryGuid
    {
        get
        {
            var index = Id.LastIndexOf('{');
            if (index < 0 || !Guid.TryParse(Id[index..], out var parsed))
                throw new FormatException("Windows endpoint ID has no valid GUID.");
            return parsed.ToString("B").ToUpperInvariant();
        }
    }
}

/// <summary>
/// Enumerates physical/virtual Windows MMDevice capture and render endpoints.
/// Uses the public Windows Core Audio COM API and does not open audio streams.
/// </summary>
internal static class EndpointCatalog
{
    private static readonly Guid FriendlyNameProperty = new("a45c254e-df1c-4efd-8020-67d146a850e0");
    private const int ActiveAndUnplugged = 1 | 2 | 4 | 8;
    private const string DevicePrefix = @"SWD\MMDEVAPI\";

    public static List<EndpointDevice> Enumerate()
    {
        var devices = new List<EndpointDevice>();
        var enumerator = (IMMDeviceEnumerator)new MMDeviceEnumeratorClass();
        try
        {
            Append(devices, enumerator, AudioDirection.Capture);
            Append(devices, enumerator, AudioDirection.Render);
        }
        finally { Marshal.ReleaseComObject(enumerator); }
        return devices.OrderBy(x => x.Direction).ThenBy(x => x.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    private static void Append(List<EndpointDevice> devices, IMMDeviceEnumerator enumerator, AudioDirection kind)
    {
        Marshal.ThrowExceptionForHR(enumerator.EnumAudioEndpoints(kind, ActiveAndUnplugged, out var collection));
        try
        {
            Marshal.ThrowExceptionForHR(collection.GetCount(out var count));
            for (uint index = 0; index < count; index++)
            {
                Marshal.ThrowExceptionForHR(collection.Item(index, out var device));
                try
                {
                    Marshal.ThrowExceptionForHR(device.GetId(out var rawId));
                    Marshal.ThrowExceptionForHR(device.GetState(out var state));
                    var name = GetName(device) ?? rawId;
                    var id = rawId.StartsWith(DevicePrefix, StringComparison.OrdinalIgnoreCase)
                        ? rawId : DevicePrefix + rawId;
                    var direction = kind == AudioDirection.Capture ? "Capture" : "Render";
                    if (id.Length <= 240 && id.Contains("{", StringComparison.Ordinal))
                        devices.Add(new EndpointDevice(id, name, direction, (state & 1) == 1));
                }
                finally { Marshal.ReleaseComObject(device); }
            }
        }
        finally { Marshal.ReleaseComObject(collection); }
    }

    private static string? GetName(IMMDevice device)
    {
        Marshal.ThrowExceptionForHR(device.OpenPropertyStore(0, out var store));
        try
        {
            var key = new PropertyKey(FriendlyNameProperty, 14);
            if (store.GetValue(ref key, out var value) < 0) return null;
            try { return value.VarType == 31 ? Marshal.PtrToStringUni(value.Pointer) : null; }
            finally { PropVariantClear(ref value); }
        }
        finally { Marshal.ReleaseComObject(store); }
    }

    public static string GetAssociationStatus(EndpointDevice device)
    {
        // Read-only diagnostic; never edit OEM sound effect properties.
        var path = $@"SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\{device.Direction}\{device.RegistryGuid}\FxProperties";
        using var key = Registry.LocalMachine.OpenSubKey(path);
        if (key is null) return "No endpoint effects available";
        foreach (var property in new[]
        {
            "{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},7",
            "{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},15"
        })
        {
            var current = key.GetValue(property);
            var strings = current switch
            {
                string text => new[] { text },
                string[] items => items,
                _ => []
            };
            if (strings.Any(value =>
                value.Equals("{E47AA197-5291-473D-985C-9221E4AA6381}", StringComparison.OrdinalIgnoreCase) ||
                value.Equals("{4D805E1C-63A6-4E5C-A736-FAB66F339491}", StringComparison.OrdinalIgnoreCase)))
                return "Effect registered; runtime activation not verified";
        }
        return "Not attached to Windows Audio Engine";
    }

    [DllImport("ole32.dll")]
    private static extern int PropVariantClear(ref PropVariant property);

    private enum AudioDirection { Render = 0, Capture = 1 }
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    private class MMDeviceEnumeratorClass { }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown),
     Guid("A95664D2-9614-4F35-A746-DE8DB63617E6")]
    private interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(AudioDirection flow, int states, out IMMDeviceCollection devices);
        [PreserveSig] int GetDefaultAudioEndpoint(AudioDirection flow, int role, out IMMDevice device);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice device);
        [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr callback);
        [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr callback);
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown),
     Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E")]
    private interface IMMDeviceCollection
    {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int Item(uint index, out IMMDevice device);
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown),
     Guid("D666063F-1587-4E43-81F1-B948E807363F")]
    private interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint context, IntPtr activationParameters, out IntPtr result);
        [PreserveSig] int OpenPropertyStore(int mode, out IPropertyStore properties);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetState(out uint state);
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown),
     Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
    private interface IPropertyStore
    {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int GetAt(uint index, out PropertyKey key);
        [PreserveSig] int GetValue(ref PropertyKey key, out PropVariant value);
        [PreserveSig] int SetValue(ref PropertyKey key, ref PropVariant value);
        [PreserveSig] int Commit();
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PropertyKey
    {
        public Guid Guid;
        public uint Id;
        public PropertyKey(Guid guid, uint id) { Guid = guid; Id = id; }
    }
    [StructLayout(LayoutKind.Explicit)]
    private struct PropVariant
    {
        [FieldOffset(0)] public ushort VarType;
        [FieldOffset(8)] public IntPtr Pointer;
    }
}