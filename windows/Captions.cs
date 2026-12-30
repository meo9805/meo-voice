using System;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

// Use a bounded sliding window; the final transcript always uses the original audio.
sealed partial class Studio
{
    readonly TextBlock caption=new(){MaxWidth=388,FontSize=15,Foreground=Brushes.White,
        TextWrapping=TextWrapping.Wrap,TextAlignment=TextAlignment.Center,Margin=new Thickness(16,9,16,0),
        Visibility=Visibility.Collapsed};
    CancellationTokenSource? partial;
    int lastSnapshot;
    bool decoding;
    void ClearCaption(){
        partial?.Cancel();partial=null;lastSnapshot=0;
        caption.Visibility=Visibility.Collapsed;caption.Text="";
        if(hud.Height!=62)ResizeHud(false);
        if(phase=="recording")preview="";
    }
    void ResizeHud(bool visible){
        var bottom=hud.Top+hud.Height;var middle=hud.Left+hud.Width/2;
        hud.Width=visible?430:342;hud.Height=visible?114:62;
        if(hud.IsVisible){hud.Top=bottom-hud.Height;hud.Left=middle-hud.Width/2;}
    }
    async void MaybeCaption(long elapsed){
        if(phase!="recording"||cfg.Guard||!cfg.LiveCaption||enrolling||demo||decoding||elapsed<550)return;
        float[] fragment;
        lock(buffer){
            int count=test?Math.Min(buffer.Count,(int)(elapsed*16)):buffer.Count;
            if(count-lastSnapshot<8000)return;
            lastSnapshot=count;
            int n=Math.Min(count,16000*7);
            fragment=buffer.GetRange(count-n,n).ToArray();
        }
        if(!fragment.TakeLast(10000).Any(x=>Math.Abs(x)>.006f))return;
        var session=operation;
        var cts=partial=new CancellationTokenSource();
        decoding=true;
        try{
            var result=await Task.Run(()=>engine.Decode(fragment,cts.Token),cts.Token);
            if(cts.IsCancellationRequested||operation!=session||phase!="recording"||cfg.Guard||!cfg.LiveCaption||result.Length==0)return;
            if(!times.ContainsKey("firstCaption"))times["firstCaption"]=(int)(Now-start);
            preview=result;
            caption.Text=result.Length<=40?result:"…"+result[^39..];
            if(hud.IsVisible && caption.Visibility!=Visibility.Visible){
                caption.Visibility=Visibility.Visible;
                ResizeHud(true);
            }
            Send(new{preview});
        }catch(OperationCanceledException){}catch(Exception){/* The final pass is independent. */}
        finally{if(partial==cts)partial=null;cts.Dispose();decoding=false;}
    }
}
