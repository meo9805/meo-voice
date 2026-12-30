using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

using System.Linq;

static class Updates
{
    const string Public = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEt3IRDhda3iL89zHWqawz5D5gSdcHR1r+FD1xgPFCEv6R8bt8PtntvEbT3DFd0aT8dYlXYtuL4LzbXjKgMehvfQ==";
    static readonly string[] Roots = ["https://updates.alonglight.com/meo-voice/windows/x64/", "https://get.alonglight.com/meo-voice/windows/x64/"];
    static int preferred;
    static readonly HttpClient Http = new(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false }) { Timeout = TimeSpan.FromMinutes(6) };
    public record Release(string Version, string Sha256, long Bytes, string ExeSha256, string Product);
    static readonly string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"MeoVoice","Versions");
    public static readonly Version Current=typeof(Updates).Assembly.GetName().Version!;
    public static string Display=>Current.ToString(3);
    public static string Describe(Release next)=>Version.Parse(next.Version).ToString(3);
    static string Hash(string path){using var f=File.OpenRead(path);return Convert.ToHexString(SHA256.HashData(f));}
    static void RequireBinary(string directory,Release r){
        string exe=Path.Combine(directory,"MeoVoice.exe");
        if(!File.Exists(exe)||Hash(exe)!=r.ExeSha256||FileVersionInfo.GetVersionInfo(exe).FileVersion!=r.Version)
            throw new InvalidDataException("Unexpected application version");
    }
    // The original portable shortcut follows a verified, newer version. A broken
    // or missing installation falls back to this copy without losing settings.
    public static bool Follow(string? root=null,bool probe=false){
        try {
            root??=Root;
            string key=File.ReadAllText(Path.Combine(root,"current")).Trim();
            if(!Guid.TryParseExact(key,"N",out _))return false;
            var dir=Path.Combine(root,key);
            var r=Verify(File.ReadAllBytes(Path.Combine(dir,"release.json")),Current);
            if(r==null)return false;
            RequireBinary(dir,r);
            if(!probe)Start(dir);
            return true;
        }catch{return false;}
    }
    public static void Start(string folder, bool probe=false){
        var info=new ProcessStartInfo(Path.Combine(folder,"MeoVoice.exe")){WorkingDirectory=folder,UseShellExecute=false};
        info.ArgumentList.Add(probe?"--verify-update":"--after-update");
        info.ArgumentList.Add(Environment.ProcessId.ToString());
        if(Process.Start(info)==null)throw new IOException();
    }
    public static void WaitForExit(string[] args){
        if(args.Length!=2||args[0]!="--after-update"||!int.TryParse(args[1],out int pid))return;
        try{using var prev=Process.GetProcessById(pid);prev.WaitForExit(12000);}catch(ArgumentException){}
    }
    static byte[]? signed;
    public static void Activate(string folder,Release r,string? root=null){
        root??=Root;
        RequireBinary(folder,r);
        var id=Path.GetFileName(folder);
        if(!Guid.TryParseExact(id,"N",out _)||Path.GetDirectoryName(folder)!=root)throw new InvalidDataException();
        var pointer=Path.Combine(root,"current");
        var tmp=pointer+"."+id;
        File.WriteAllText(tmp,id);
        File.Move(tmp,pointer,true);
    }
    public static Release? Verify(byte[] envelope, Version current)
    {
        using var doc = JsonDocument.Parse(envelope);
        var data = doc.RootElement.GetProperty("data").GetBytesFromBase64();
        var signature = doc.RootElement.GetProperty("signature").GetBytesFromBase64();
        using var ec = ECDsa.Create();
        ec.ImportSubjectPublicKeyInfo(Convert.FromBase64String(Public), out _);
        if (!ec.VerifyData(data, signature, HashAlgorithmName.SHA256)) throw new InvalidDataException();
        var release = JsonSerializer.Deserialize<Release>(data) ?? throw new InvalidDataException();
        var v = Version.Parse(release.Version);
        if (release.Product!="meo-voice-windows-x64"||release.Sha256?.Length!=64||release.ExeSha256?.Length!=64||v.ToString(4) != release.Version || release.Bytes < 1 || release.Bytes > 500_000_000) throw new InvalidDataException();
        return v > current ? release : null;
    }

    public static async Task<Release?> Latest()
    {
        try { return await Check(preferred); }
        catch (Exception e) when(e is HttpRequestException or OperationCanceledException or IOException) {
            preferred = 1 - preferred;
            return await Check(preferred);
        }
    }

    static async Task<Release?> Check(int index)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(8));
        using var response = await Http.GetAsync(Roots[index] + "latest.json", HttpCompletionOption.ResponseHeadersRead, timeout.Token);
        response.EnsureSuccessStatusCode();
        await response.Content.LoadIntoBufferAsync(16384, timeout.Token);
        var bytes=await response.Content.ReadAsByteArrayAsync(timeout.Token);
        var release=Verify(bytes,Current);
        signed=bytes;return release;
    }

    public static async Task<string> Download(Release release, IProgress<int>? progress=null,string? root=null)
    {
        var envelope=signed;
        if(envelope==null||Verify(envelope,Current)!=release)throw new InvalidDataException();
        string folder=Path.Combine(root??Root,Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(folder);
        try {
        using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(8));
        var ct = timeout.Token;
        await using var file = new FileStream(folder + ".part", FileMode.CreateNew, FileAccess.ReadWrite, FileShare.None, 81920, FileOptions.Asynchronous | FileOptions.DeleteOnClose);
        var buffer = new byte[81920];
        for (int attempt=0;attempt<3;attempt++) {
            try {
                using var req = new HttpRequestMessage(HttpMethod.Get, Roots[(preferred+attempt)%2]+$"MeoVoice-{release.Version}.zip");
                if(file.Length>0) req.Headers.Range = new(file.Length,null);
                using var res = await Http.SendAsync(req,HttpCompletionOption.ResponseHeadersRead,ct);
                res.EnsureSuccessStatusCode();
                if (res.StatusCode == System.Net.HttpStatusCode.OK) { file.SetLength(0); file.Position=0; }
                else if(res.Content.Headers.ContentRange?.From != file.Length) throw new InvalidDataException();
                await using var input = await res.Content.ReadAsStreamAsync(ct);
                int count;
                while ((count = await input.ReadAsync(buffer, ct).AsTask().WaitAsync(TimeSpan.FromSeconds(35),ct)) > 0) {
                    if (file.Length + count > release.Bytes) throw new InvalidDataException();
                    await file.WriteAsync(buffer.AsMemory(0, count), ct);
                    progress?.Report((int)(file.Length*100/release.Bytes));
                }
                if (file.Length == release.Bytes) break;
            } catch (Exception e) when(attempt < 2 && !ct.IsCancellationRequested && e is HttpRequestException or IOException or TimeoutException or OperationCanceledException) { }
        }
        file.Position = 0;
        if (file.Length != release.Bytes || Convert.ToHexString(await SHA256.HashDataAsync(file, ct)) != release.Sha256) throw new InvalidDataException();
        file.Position = 0;
        await Task.Run(() => {
            using var zip=new ZipArchive(file,ZipArchiveMode.Read,true);
            if(zip.Entries.Count>256 || zip.Entries.Sum(e=>e.Length)>700_000_000)throw new InvalidDataException();
            foreach(var e in zip.Entries) {
                if(!e.FullName.StartsWith("meo-voice/",StringComparison.Ordinal))throw new InvalidDataException();
            }
            zip.ExtractToDirectory(folder);
            var sub=Path.Combine(folder,"meo-voice");
            foreach(string dir in Directory.GetDirectories(sub))Directory.Move(dir,Path.Combine(folder,Path.GetFileName(dir)));
            foreach(string f in Directory.GetFiles(sub))File.Move(f,Path.Combine(folder,Path.GetFileName(f)));
            Directory.Delete(sub);
            RequireBinary(folder,release);
            File.WriteAllBytes(Path.Combine(folder,"release.json"),envelope);
        }, ct);
        return folder;
        }catch{try{Directory.Delete(folder,true);}catch{}throw;}
    }
}
