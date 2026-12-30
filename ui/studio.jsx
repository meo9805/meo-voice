import {Dusk} from "./Dusk.jsx";
import {Workspace,Shortcuts} from "./Workspace.jsx";
import {Learning} from "./Learning.jsx";
import React, {
  useState as state,
  useEffect as effect,
  useRef as ref,
} from "react";
import { createRoot } from "react-dom/client";
import { AnimatePresence, motion, MotionConfig } from "motion/react";
import * as Dialog from "@radix-ui/react-dialog";
import * as Select from "@radix-ui/react-select";
import * as Switch from "@radix-ui/react-switch";
import {
  AudioLines,
  History,
  BookOpen,
  TextQuote,
  Fingerprint,
  Settings2,
  ChevronDown,
  ChevronRight,
  ShieldCheck,
  PenLine,
  ShieldOff,
  Mic,
  MicOff,
  Pause,
  Play,
  Check,
  Copy,
  Trash2,
  Pencil,
  Plus,
  Search,
  X,
  Keyboard,
  Lock,
  Square,
  RefreshCw,
  ChevronLeft,
  Volume2,
  Globe,
  Monitor,
  Sun,
  Moon,
  ArrowRight,
  CheckCircle2,
  Info,
  ArrowUpRight,
  KeyRound,
  Import,
  LoaderCircle,
  FileText,
  Undo2,
  House,
  Languages,
  MessageCircle,
  CornerDownLeft,
  ClipboardPaste,
  SlidersHorizontal,
  CircleAlert,
  MousePointer2,
} from "lucide-react";
const pages = ["听写", "最近记录", "个人词典", "快捷短语", "我的声纹", "设置","文风与行业","学习记录"];
const modes = ["本机听写", "智能整理", "每句整理"];
const ease = [0.22, 1, 0.36, 1],
  spring = { type: "spring", stiffness: 490, damping: 39, mass: 0.86 };
const empty = {
  page: "听写",
  phase: "idle",
  lang: "zh_CN",
  platform: "mac",
  entries: [],
  terms: [],
  phrases: [],
  key: "·",
  gesture: "点按切换",
  mode: modes[0],
  writing: "自然口吻",
  theme: "跟随系统",
  preview: "",
  modelReady: true,
  liveCaption: true,
};
let current = empty,
  dispatch,
  openDialog,
  toast,
  timer;
const post = (action, value = "") => {
  if (action === "page") {
    current = {
      ...current,
      tabHint: value === "快捷操作" ? "快捷操作" : "输入",
    };
    if (value === "快捷操作") value = "设置";
  }
  const packet = { action, value };
  if (window.webkit?.messageHandlers?.studio)
    window.webkit.messageHandlers.studio.postMessage(packet);
  else if (window.chrome?.webview) window.chrome.webview.postMessage(packet);
  else window.fixture?.(packet);
};
document.addEventListener("mousedown",e=>{
  if (!e.isTrusted || e.button!==0 || current.platform!=="mac" || e.defaultPrevented ||
      e.target.closest('button,input,textarea,label,a,kbd,[contenteditable],[role="dialog"],[role="combobox"],[role="option"],[role="switch"]')) return;
  if(e.target.closest(".welcome-top,.welcome-scene,.workspace header,.desk,.brandline,.rail,.welcome-foot") ||
     e.target.matches(".page,main,.welcome,.welcome>section,.device-line")) {
    e.preventDefault();
    post("dragBackground");
  }
});
const pref = (field, value) => post("pref", { field, value });
window.receive = (patch) => {
  if (patch.levels) {
    levels = patch.levels;
    if (Object.keys(patch).length === 1) return;
  }
  if (patch.notice) toast?.(patch.notice);
  if (patch.selectApp) patch.pane = "按应用";
  if (patch.reviewID) {
    openDialog?.(v=>v?.kind==="edit" && v.id===patch.reviewID ? {...v,review:patch,waiting:false}:v);
    return;
  }
  if (patch.suggestions !== undefined) {
    openDialog?.((v) =>
      v?.kind === "edit" && v.id === patch.forID ? { ...v, suggestions: patch.suggestions, forText:patch.forText } : v,
    );
    return;
  }
  if (patch.active && !current.active) openDialog?.(v=>v?.kind==="edit"?null:v);
  const prev = current;
  if (patch.page && patch.page !== prev.page) {
    document.querySelector("main")?.scrollTo(0, 0);
    openDialog?.(null);
  }
  current = { ...current, ...patch };
  if (current.hint && current.hint !== prev.hint) toast?.(current.hint);
  const appearance =
    current.theme === "跟随系统"
      ? matchMedia("(prefers-color-scheme:dark)").matches
        ? "深色"
        : "浅色"
      : current.theme;
  if(document.documentElement.dataset.theme!==appearance)document.documentElement.dataset.theme=appearance;
  dispatch?.(current);
};
window.chrome?.webview?.addEventListener("message", (e) =>
  window.receive(e.data),
);
let levels = [];
function Logo() {
  return (
    <svg width="37" height="37" viewBox="0 0 40 40" aria-hidden>
      <rect x="1" y="1" width="38" height="38" rx="12" fill="var(--accent)" />
      <path
        fill="white"
        d="M7 21Q6 9 8 9L15 14Q20 12 25 14L32 9Q34 9 33 21Q34 32 20 32Q6 32 7 21Z"
      />
      <path
        stroke="#27262a"
        strokeLinecap="round"
        strokeWidth="2.4"
        d="M14 21v2m12-2v2"
      />
      <path
        stroke="var(--accent)"
        strokeWidth="1.6"
        strokeLinecap="round"
        d="M17 26v1m3-3v5m3-3v1"
      />
    </svg>
  );
}
function Icon({ icon: I, label, onClick, ...p }) {
  return (
    <button
      type="button"
      className="icon"
      title={label}
      aria-label={label}
      onClick={onClick}
      {...p}
    >
      <I />
    </button>
  );
}
function Segment({ label, items, value, set, disabled = false, id }) {
  const options = items.map((x) => (typeof x === "string" ? [x, x] : x));
  return (
    <div role="group" aria-label={label} className="segment">
      {options.map(([k, text]) => (
        <button
          key={k}
          disabled={disabled}
          aria-pressed={k === value}
          onClick={() => set(k)}
        >
          {k === value && (
            <motion.i layoutId={id || label} transition={spring} />
          )}
          <span>{text}</span>
        </button>
      ))}
    </div>
  );
}
function Toggle({ label, checked, set, disabled }) {
  return (
    <Switch.Root
      aria-label={label}
      checked={!!checked}
      onCheckedChange={set}
      disabled={disabled}
      className="switch"
    >
      <Switch.Thumb />
    </Switch.Root>
  );
}
function modelState(s) {
  if(s.modelError)return s.modelError;
  if(s.modelPercent>=100)return "下载完成，正在校验并加载…";
  if(s.modelPercent>=0)return "正在下载离线模型 · "+s.modelPercent+"% · 约 196 MB";
  return "正在检查本机的语音模型…";
}
function MicPicker({s}) {
  const items = [["system",!s.micUID && s.inputDevice && s.inputDevice!=="未检测到输入设备" ? "跟随系统 · "+s.inputDevice : "跟随系统"],
    ...s.micOptions.map(o=>[o.uid,o.name])];
  if(s.micUID && !s.micOptions.some(o=>o.uid===s.micUID)) items.push([s.micUID,(s.micName||"麦克风")+" · 已断开"]);
  return <div className="mic-choice">
    <Pick label="输入麦克风" value={s.micUID||"system"} items={items}
      disabled={s.active||s.enrolling} set={v=>pref("micUID",v==="system"?"":v)}/>
  </div>
}

function Pick({ items, value, label, set, disabled }) {
  return (
    <Select.Root value={value} onValueChange={set} disabled={disabled}>
      <Select.Trigger className="pick" aria-label={label}>
        <Select.Value />
        <ChevronDown size={14} />
      </Select.Trigger>
      <Select.Portal>
        <Select.Content
          className="options"
          position="popper"
          align="end"
          sideOffset={6}
          collisionPadding={12}
        >
          <Select.Viewport>
            {items.map((x) => {
              const [key, name] = typeof x === "string" ? [x, x] : x;
              return (
                <Select.Item className="option" key={key} value={key}>
                  <Select.ItemText>{name}</Select.ItemText>
                  <Select.ItemIndicator>
                    <Check size={15} />
                  </Select.ItemIndicator>
                </Select.Item>
              );
            })}
          </Select.Viewport>
        </Select.Content>
      </Select.Portal>
    </Select.Root>
  );
}
function Row({ label, help, icon: I, children }) {
  return (
    <div className="row">
      {I && <I />}
      <div className="flex">
        <strong>{label}</strong>
        {help && <small>{help}</small>}
      </div>
      {children}
    </div>
  );
}
function Heading({ title, children }) {
  return (
    <header>
      <h1>{title}</h1>
      {children}
    </header>
  );
}
function Wave({ live, compact = false }) {
  const el = ref();
  effect(() => {
    const canvas = el.current,
      c = canvas.getContext("2d");
    const count = compact ? 27 : 117,
      arr = Array(count).fill(0);
    let id,
      start = performance.now(),
      last = 0;
    const media = matchMedia("(prefers-reduced-motion: reduce)");
    function paint(t) {
      if (live) id = requestAnimationFrame(paint);
      if (live && last && t - last < 16) return;
      last = t;
      let { width: w, height: h } = canvas.getBoundingClientRect(),
        d = devicePixelRatio;
      if (!w || !h) return;
      if (
        canvas.width !== Math.round(w * d) ||
        canvas.height !== Math.round(h * d)
      ) {
        canvas.width = Math.round(w * d);
        canvas.height = Math.round(h * d);
      }
      c.setTransform(d, 0, 0, d, 0, 0);
      c.clearRect(0, 0, w, h);
      const step = w / count,
        accent = getComputedStyle(canvas).getPropertyValue("--accent");
      for (let i = 0; i < count; i++) {
        const u = i / (count - 1),
          x = step * (i + 0.5),
          a = Math.abs(u - 0.5) * 2;
        const base =
          Math.exp(-Math.pow((a - 0.34) * 4.7, 2)) * 0.45 +
          Math.exp(-Math.pow((a - 0.09) * 10, 2)) * 0.68;
        const v = live
          ? levels[Math.floor(u * (levels.length - 1))] || 0
          : base *
            (0.64 + 0.28 * Math.cos(i * 2.65) + 0.13 * Math.cos(i * 0.95));
        arr[i] +=
          (v - arr[i]) *
          (media.matches || !live ? 1 : v > arr[i] ? 0.38 : 0.18);
        const y = Math.max(1.5, Math.min(0.96, arr[i]) * (h - 5) * 0.5);
        c.lineCap = "round";
        c.lineWidth = Math.min(3.1, step * 0.53);
        c.strokeStyle = compact ? "#fff" : accent;
        c.globalAlpha = compact
          ? 1
          : Math.min(1, 0.22 + arr[i] * 1.5 + (1 - a) * 0.45);
        c.beginPath();
        c.moveTo(x, h / 2 - y);
        c.lineTo(x, h / 2 + y);
        c.stroke();
      }
    }
    function resize() {
      cancelAnimationFrame(id);
      paint(performance.now());
    }
    const observer = new ResizeObserver(resize);
    observer.observe(canvas);
    return () => {
      observer.disconnect();
      cancelAnimationFrame(id);
    };
  }, [live, compact]);
  return <canvas ref={el} aria-hidden className={compact ? "mini" : "wave"} />;
}
function Clock({ start }) {
  const [now, set] = state(Date.now());
  effect(() => {
    const i = setInterval(() => set(Date.now()), 250);
    return () => clearInterval(i);
  }, []);
  const n = Math.max(0, Math.floor((now - start) / 1000)) || 0;
  return (
    <time>
      {String(Math.floor(n / 60)).padStart(2, "0")}:
      {String(n % 60).padStart(2, "0")}
    </time>
  );
}
function origin(x) {
  if (x.source === "智能整理") return x.reason === "校对无改动" ? "DeepSeek · 无改动" : "DeepSeek 校对";
  if (x.source === "保留原文") return (x.reason || "未采用") + " · 用本机结果";
  if (x.source === "本机") return x.reason || "本机";
  return x.source;
}
function Recorder({ s, dismiss }) {
  const recent = s.entries.find(x=>x.id === s.latestID) || (!s.latestID && s.entries[0]);
  const voiceMode = s.purpose || (s.demo ? "试写" : "听写");
  const on = s.phase === "recording",
    busy = ["finishing", "polishing"].includes(s.phase),
    ok = s.phase === "complete",
    failed = s.phase === "failure";
  const label = on
    ? s.demo
      ? "正在试听"
      : s.designPreview ? "示例播放中" : s.purpose
        ? s.purpose + " · 正在听"
        : s.protected
          ? (s.platform==="mac"?"正在听 · 只转写匹配的声音":"正在听 · 结束后按声纹筛选")
          : "正在听"
    : failed
      ? s.message
      : busy
        ? s.title
        : ok
          ? s.message
          : !s.ready
            ? "准备识别资源"
            : !s.microphone
              ? s.platform === "win"
                ? "检查输入设备"
                : "开启麦克风"
              : "开始听写";
  const canDemo = s.platform === "win" && !s.microphone && s.ready;
  const act = () =>
    post(
      on
        ? s.demo
          ? "cancel"
          : "finish"
        : !s.ready
          ? "language"
          : canDemo
            ? "demo"
            : !s.microphone
              ? "mic"
              : "start",
    );
  return (
    <section
      className={"recorder " + (on ? "live" : failed ? "failed" : "")}
      aria-label={voiceMode}
    >
      <div className="instrument">
        {(ok||failed)&&<button className="dismiss-result" onClick={dismiss}>{ok?"收起结果":"返回听写"}<X/></button>}
        <div className="live-source">
          {s.destinationName || (s.demo ? "本机示例" : "在 meo 内听写")}
          {s.active && !s.demo && !s.purpose && s.currentStyle && " · "+(s.localOnly?"仅本机":s.currentStyle)}
        </div>
        {s.preview && !failed && s.phase !== "idle" ? (
          <div
            className="transcript"
            ref={(node) => {
              if (node && on) node.scrollTop = node.scrollHeight;
            }}
          >
            {s.preview}
          </div>
        ) : (
          <Wave live={on} />
        )}
        <motion.div layout="position" className="transport" transition={spring}>
          {on || busy ? (
            <>
              {!s.writingNow && (
                <Icon
                  icon={X}
                  label="取消听写 · Esc"
                  onClick={() => post("cancel")}
                />
              )}
              <span className="reading">
                {on ? (
                  <>
                    <i className="pulse" />
                    <Clock start={s.start} />
                  </>
                ) : (
                  <LoaderCircle className="spin" />
                )}
                {label}
              </span>
              {on && !s.demo && (
                <button className="primary" onClick={act}>
                  <Square size={12} fill="currentColor" />
                  完成
                </button>
              )}
              {s.phase === "polishing" &&
                !s.purpose &&
                s.platform === "mac" && (
                  <button className="secondary" onClick={() => post("take")}>
                    使用原文
                  </button>
                )}
            </>
          ) : (
            <>
              {ok && !s.demo && recent && (
                <button className="secondary review-action" onClick={() => openDialog({ kind:"edit", ...recent })}>
                  <Pencil size={14}/>对照与纠正
                </button>
              )}
              <button className="primary" onClick={act}>
                {canDemo ? <Play /> : <Mic size={18} />}
                {canDemo
                  ? "试听示例"
                  : failed
                    ? "再试一次"
                    : ok
                      ? "再听写"
                      : label}
              </button>
              {ok && (
                <Icon
                  icon={Copy}
                  label="复制结果"
                  onClick={() => post("copy", s.preview)}
                />
              )}
            </>
          )}
        </motion.div>
      </div>
      <div className="strip">
        {on || busy ? (
          <span>
            {s.writingNow
              ? "正在核对输入框"
              : on
                ? (s.secondsLeft<=60 ? "剩余 "+s.secondsLeft+" 秒，到时自动收尾" : "Esc 取消")
                : s.phase === "polishing"
                  ? "DeepSeek"
                  : s.protected
                    ? "正在本机核验"
                    : "正在处理"}
          </span>
        ) : failed ? (
          <span role="alert">{s.message}</span>
        ) : ok ? (
          <span>
            {s.needsReview ? <Info size={15} /> : <CheckCircle2 size={15} />}
            {s.message}
            {!s.demo && recent && <small className="outcome">{origin(recent)} · {recent.ms} 毫秒</small>}
          </span>
        ) : (
          <button onClick={() => post("page", "设置")}>
            <kbd>{s.key}</kbd>
            {s.paused
              ? "快捷键已暂停"
              : s.gesture === "点按切换"
                ? "点按开始，再按结束"
                : s.gesture === "按住说话"
                  ? "按住说话，松开输入"
                  : "长按说话，轻点免提"}
          </button>
        )}
        {(s.lang === "zh_CN" || s.lang === "auto") && !canDemo && !s.active && (
          <button onClick={() => post("demo")}>
            <Play size={13} />
            试听示例
          </button>
        )}
      </div>
    </section>
  );
}
function Items({ items, kind, s }) {
  if(kind==="edit")return items.map(x=>{
    const dt=new Date(x.date), day=new Date(),sameDay=dt.toDateString()===day.toDateString();
    const needs=x.receipt && !["已输入","仅预览"].includes(x.receipt);
    const Source= x.source==="语音翻译"?Languages:x.source==="语音提问"?MessageCircle: /Codex|终端|Code/.test(x.app)?Monitor:/微信|信息|飞书/.test(x.app)?MessageCircle:/备忘录|文稿|Notion/.test(x.app)?FileText:AudioLines;
    return <article key={x.id} className="journal">
      <button className="line-open" onClick={()=>openDialog({kind,...x})} title="对照与纠正">
        <div className="line-meta">
          <Source/><b>{x.app||"meo"}</b>
          <time>{(!sameDay?(dt.getMonth()+1)+" 月 "+dt.getDate()+" 日 ":"")+dt.toLocaleTimeString("zh-CN",{hour:"2-digit",minute:"2-digit",hour12:false})}</time>
          {x.verified&&<span className="verification" title="声纹通过"><ShieldCheck className="pass"/>{s.page!=="听写"&&"声纹通过"}</span>}
          {s.page!=="听写"&&<span className="origin">{[x.style,origin(x),x.parts>1&&x.parts+" 段",x.ms!=null&&x.ms+" 毫秒"].filter(Boolean).join(" · ")}</span>}
          {s.page==="听写"&&x.source==="保留原文"&&<em>保留原文</em>}
          {x.receipt==="已输入"&&<em className="done">已输入</em>}
          {x.originalOutput&&<em>已纠正</em>}
          {needs?<em className="review">{x.receipt}</em>:x.receipt==="仅预览"?<em>仅预览</em>:null}
        </div>
        <span className="line-text">{x.text||x.raw}</span>
      </button>
      <div className="line-buttons">
        {s.page!=="听写"&&x.appID&&<Icon icon={SlidersHorizontal} label="设置此应用的文风" onClick={()=>{window.receive({selectApp:x.appID});post("page","文风与行业")}}/>}
        <Icon icon={Pencil} label="编辑" onClick={()=>openDialog({kind,...x})}/>
        <Icon icon={Copy} label="复制" onClick={()=>post("copy",x.text||x.raw)}/>
        {s.page!=="听写"&&<Icon label="删除" icon={Trash2} disabled={s.active} onClick={()=>openDialog({kind:"delete",target:kind,id:x.id})}/>}
      </div>
    </article>
  });
  return items.map((x) => (
    <article key={x.id}>
      <button className="excerpt" onClick={()=>openDialog({kind,...x})}>
        {x.heard ? <><b>{x.heard}</b><ArrowRight/><span>{x.written}</span></> : <><b>{x.written}</b><i className="origin">识别提示</i></>}
        {x.origin && <i className="origin">{x.origin}</i>}
        {kind==="term"&&s.learnedIDs?.includes(x.id)&&<i className="learned">自动学习</i>}
      </button>
      <div className="actions">
        <Icon
          label="复制"
          icon={Copy}
          onClick={() => post("copy", x.text || x.written)}
        />
        <Icon
          label="编辑"
          icon={Pencil}
          onClick={() => openDialog({ kind, ...x })}
        />
        <Icon
          label="删除"
          icon={Trash2}
          disabled={s.active}
          onClick={() => openDialog({ kind: "delete", target: kind, id: x.id })}
        />
      </div>
    </article>
  ));
}
function Home({ s }) {
  const [guide, setGuide] = state(false);
  const mac = s.platform === "mac",
    armed = s.trialArmed,
    busy = s.active || s.enrolling;
  const missing = s.microphone && s.inputDevice==="未检测到输入设备";
  const ready = s.connected && s.microphone && !missing && s.ready && !s.paused;
  const permission = !mac&&!s.ready ? "language" : missing ? "sound" : !s.microphone
    ? "mic"
    : !s.connected
      ? "access"
      : !s.ready
        ? "language"
        : s.paused
          ? "pause"
          : null;
  const fix = {
    sound:"检查声音输入",
    mic: mac ? "允许麦克风" : "检查输入设备",
    access: mac ? "开启辅助功能" : "重新连接快捷键",
    language: mac?"准备语言资源":s.modelError?"重新下载":"正在准备…",
    pause: "恢复听写键",
  };
  const how =
    s.gesture === "按住说话"
      ? "按住说话，松开输入"
      : s.gesture === "点按切换"
        ? "点按开始，再按结束"
        : "点按切换或按住说话";
  const local = () =>
    post(!s.ready ? "language" : !s.microphone ? "mic" : "start");
  effect(() => {
    if (s.active) setGuide(false);
  }, [s.active]);
  const showResult =
    s.active ||
    (!guide &&
      (s.phase === "failure" ||
        (s.phase === "complete" &&
          (s.needsReview ||
            !s.destinationName ||
            s.purpose === "语音提问" ||
            s.demo))));
  return (
    <>
      <Heading title="听写">
        <Shortcuts s={s} post={post} busy={busy}/>
        <Pick
          label="整理模式"
          value={s.mode}
          items={modes}
          set={(v) => pref("mode", v)}
          disabled={busy}
        />
      </Heading>
      <div className="canvas-wrap">
      <div className="paper main-recorder">
      {showResult && !armed ? (
        <Recorder s={s} dismiss={()=>setGuide(true)}/>
      ) : (
        <div className={"desk " + (armed ? "armed" : "")}>
          <div className="guide">
            <div className="guide-top">
              {armed ? (
                <MousePointer2 />
              ) : ready ? (
                <Keyboard />
              ) : (
                <CircleAlert />
              )}
              {armed
                ? "等待切换输入框"
                : ready
                  ? "全局听写已就绪"
                  : s.paused
                    ? "听写已暂停"
                    : "还差一步"}
            </div>
            <h2>
              {s.designPreview&&(armed||ready)?(armed?"正在模拟试写":"体验语音输入"):armed
                ? "点进输入框，按一下"
                : ready
                  ? s.gesture==="按住说话"?"按住":"按"
                  : !mac&&!s.ready ? s.modelError?"模型未就绪":"准备本机听写" : missing ? "没有可用的输入设备" : !s.microphone
                    ? mac?"麦克风未授权":"未检测到麦克风"
                    : !s.connected
                      ? "还不能写入其他应用"
                      : !s.ready
                        ? "准备识别语言"
                        : "恢复全局听写"}
              {!s.designPreview && (armed || ready) && <kbd>{s.key}</kbd>}
              {!s.designPreview && ready &&
                !armed &&
                (s.gesture === "按住说话" ? " 说话" : " 开始听写")}
            </h2>
            <p>
              {s.designPreview&&(armed||ready)?(armed?"示例只在此窗口显示。":"点击下方按钮试用，无需按快捷键。"):armed
                ? "30 秒内试写一行示例，不开麦、不发送。"
                : ready
                  ? s.gesture==="点按切换"?"再按一次，文字就会写到光标处。":how+"，文字会写入当前光标。"
                  : !mac&&!s.ready ? modelState(s) : missing ? (s.micUID?"选定的麦克风已断开，请重新接入或切换麦克风。":"接入麦克风，或在下方选择输入设备。") : !s.connected && s.microphone
                    ? "允许 meo 控制输入框，才能用快捷键写入文字。"
                    : !s.microphone
                      ? mac?"允许使用麦克风后，就可以说话了。":"连接麦克风后就能听写，也可以先试听示例。"
                      : !s.ready
                        ? mac?"系统语音资源准备完成后即可本机听写。":"正在加载本机识别模型，请稍候。"
                        : "恢复后即可在其他应用里听写。"}
            </p>
            <div className="desk-buttons">
              {armed ? (
                <button className="secondary" onClick={() => post("trial")}>
                  取消试写
                </button>
              ) : (
                <>
                  {!ready ? (
                    <button
                      className="primary"
                      onClick={() => post(permission)}
                      disabled={s.downloading||s.preparing}
                    >
                      {fix[permission]}
                      <ArrowUpRight />
                    </button>
                  ) : (
                    <button className="primary" onClick={local}>
                      <Mic />
                      在此听写
                    </button>
                  )}
                  {mac && ready && s.lang === "zh_CN" ? (
                    <button className="secondary" onClick={() => post("trial")}>
                      <MousePointer2 />
                      试写到光标
                    </button>
                  ) : s.lang === "zh_CN" || s.lang === "auto" ? (
                    <button
                      className="secondary"
                      onClick={() => post("demo")}
                      disabled={!s.ready}
                    >
                      <Play />
                      试听示例
                    </button>
                  ) : null}
                </>
              )}
            </div>
          </div>
          <Dusk/>
        </div>
      )}
      <div className="device-line">
        {s.microphone && s.micOptions ? <><Mic/><MicPicker s={s}/></> : <span title={s.inputDevice}>
          <Mic />
          {s.microphone ? s.inputDevice || "系统默认麦克风" : mac?"麦克风未开启":"无输入设备"}
        </span>}
        {!s.connected && s.microphone && s.ready && !busy ? (
          <button onClick={local}>仅在此听写</button>
        ) : null}

        <button className="quick-setting" onClick={()=>post("page","设置")} aria-label="输入设置" title="输入设置"><SlidersHorizontal/></button>
        <button className="voice-link" onClick={()=>post("page","我的声纹")}>{s.protected?<ShieldCheck/>:<ShieldOff/>}{s.protected?"声纹保护中":"声纹已关"}</button>
      </div>
      </div>

      </div>
      <section className="paper recent-paper">
        <div className="block-title"><h2>最近输入</h2>
          <button onClick={()=>post("page","最近记录")}>全部记录<ChevronRight/></button>
        </div>
        {s.entries.length?<Items items={s.entries.slice(0,4)} kind="edit" s={s}/>:
          <div className="resting"><History/><h2>还没有听写记录</h2>
            <p>{s.remember?"听写后可在这里查看和纠正。":"听写内容只保留到退出。"}</p>
            {ready&&!armed&&!showResult&&(s.lang==="zh_CN"||s.lang==="auto")&&<button className="try" onClick={()=>post("demo")}><Play/>试听示例</button>}
          </div>}
      </section>
      {s.conflict && s.actions?.["粘贴上一条"] === "⌃⌥⌘V" && (
        <small>noType 正在运行，重贴暂用 ⌃⌥⌘V。</small>
      )}
    </>
  );
}
function Collection({ s, index }) {
  const kind = ["edit", "term", "phrase"][index - 1],
    key = ["entries", "terms", "phrases"][index - 1],
    list = s[key];
  const [filter, setFilter] = state("全部");
  const [query, set] = state(""),
    [offset, go] = state(0);
  const filtered = list.filter(x=>kind!=="edit" || filter==="全部" || (filter==="待处理" ? (x.source==="保留原文" || x.source==="未定稿" || (x.receipt && !["已输入","仅预览"].includes(x.receipt))) : filter==="长段" ? x.parts>1 || x.seconds>=60 : filter===x.source)).filter((x) =>
    [x.heard, x.written, x.text, x.raw,x.app,x.candidate,x.originalOutput].some((y) =>
      y?.toLowerCase().includes(query.toLowerCase()),
    ),
  );
  const p = Math.min(
    offset,
    Math.max(0, Math.floor((filtered.length - 1) / 20)),
  );
  return (
    <>
      <Heading title={s.page}>
        {index === 1 ? (
          <button
            className="quiet"
            disabled={s.active || !list.length}
            onClick={() => openDialog({ kind: "clear" })}
          >
            <Trash2 />
            清空记录
          </button>
        ) : (
          <button className="primary" onClick={() => openDialog({ kind })}>
            <Plus />
            添加{index === 2 ? "词条" : "短语"}
          </button>
        )}
      </Heading>
      <p>
        {index === 1
          ? s.remember
            ? "仅在本机保留最近 50 条。"
            : "退出后清空。可在设置里开启本地保存。"
          : index === 2
            ? "有错听写法的词条会自动纠正，识别提示只辅助本机听写。"
            : "单独说出口令，整句展开为常用文字。"}
      </p>
      {index===2 && <>
        <Row label="自动学习错词" help={s.protected ? "声纹通过后，30 秒内在原输入框改正同音词或近音公司名可自动入库。只删除不学。":"开启声纹过滤后生效，只学习本人的听写。"}>
          <Toggle label="自动学习错词" checked={!!s.autoLearn} set={v=>pref("autoLearn",v)} disabled={s.active}/>
        </Row>
        {(s.canImportWords || s.importedCount>0) && <Row label="noType 词库" help={s.importedCount ?
          "已导入 "+s.importedCount+" 个词 · "+s.importedRules+" 条自动纠错" : "从这台 Mac 导入，保留现有词条。"}>
          {s.importedCount>0 && <button className="link" disabled={s.active} onClick={()=>openDialog({kind:"undoImport"})}>撤销导入</button>}
          {s.canImportWords && <button className="secondary" disabled={s.active} onClick={()=>openDialog({kind:"importTerms"})}>{s.importedCount?"导入新增":"导入词库"}</button>}
        </Row>}
        {!!s.vocabulary?.length && <div className="vocab"><small>最近常用 · 仅辅助本机识别</small><div>{s.vocabulary.map(word=><span key={word}>{word}</span>)}</div></div>}
        {!!s.learnedWords?.length && <div className="last-learned"><span>刚学会 {s.learnedWords.join("、")}</span><button className="link" onClick={()=>post("undoLearn")}>撤销学习</button></div>}
      </>}
      <label className="search">
        <Search />
        <input
          aria-label="搜索"
          value={query}
          placeholder={"搜索" + s.page}
          onChange={(e) => {
            set(e.target.value);
            go(0);
          }}
        />
        {!!query && <Icon label="清空搜索" icon={X} onClick={() => set("")} />}
      </label>
      {index===1 && !!list.length && <div className="history-filter"><Segment label="筛选听写" items={["全部","长段","待处理","语音翻译","语音提问"]} value={filter} set={v=>{setFilter(v);go(0)}}/></div>}
      {filtered.length ? (
        <Items s={s} items={filtered.slice(p * 20, p * 20 + 20)} kind={kind} />
      ) : (
        <div className="blank">
          <FileText />
          {query ? "没有匹配的内容" : "这里还没有内容"}
          {!query && index === 3 && (
            <button
              className="secondary"
              onClick={() =>
                openDialog({
                  kind,
                  heard: "回复收到",
                  written: "收到，我先确认一下，稍后回复你。",
                })
              }
            >
              试用示例短语
            </button>
          )}
        </div>
      )}
      {filtered.length > 20 && (
        <footer>
          <Icon
            label="上一页"
            icon={ChevronLeft}
            disabled={!p}
            onClick={() => go(p - 1)}
          />
          {p + 1} / {Math.ceil(filtered.length / 20)}
          <Icon
            label="下一页"
            icon={ChevronRight}
            disabled={(p + 1) * 20 >= filtered.length}
            onClick={() => go(p + 1)}
          />
        </footer>
      )}
    </>
  );
}
function Voice({ s }) {
  const busy = s.active || s.enrolling;
  return (
    <>
      <Heading title="我的声纹">
        <button className="quiet" onClick={() => openDialog({ kind: "about" })}>
          <Info />
          工作原理
        </button>
      </Heading>
      <section className="profile">
        <div className="sig">
          <Fingerprint size={43} strokeWidth={1.3} />
          {s.protected && <CheckCircle2 />}
        </div>
        <div className="flex">
          <h2>
            {s.enrolling
              ? (s.checkingVoice?"正在试说 · 请自然朗读":"请自然朗读下方文字")
              : s.hasVoice
                ? "个人声纹"
                : "还没有录入声纹"}
          </h2>
          <small>
            {s.enrolling
              ? "剩余 " + Math.ceil((1 - s.progress) * (s.checkingVoice?4.5:8)) + " 秒"
              : s.hasVoice
                ? "已保存在本机 · " +
                  (s.platform === "mac" ? "钥匙串" : "Windows 用户保护")
                : "安静环境下，朗读约 8 秒即可"}
          </small>
        </div>
        {s.enrolling ? (
          <button className="secondary" onClick={() => post("abort")}>
            取消
          </button>
        ) : s.hasVoice ? (
          <button
            className="secondary"
            disabled={busy}
            onClick={() => openDialog({ kind: "enroll" })}
          >
            <RefreshCw />
            重新录入
          </button>
        ) : s.modelReady ? (
          <button
            className="primary"
            disabled={busy}
            onClick={() => post(s.microphone ? "enroll" : "mic")}
          >
            <Mic />
            {s.microphone
              ? "开始录入 · 8 秒"
              : s.platform === "win"
                ? "检查输入设备"
                : "允许麦克风"}
          </button>
        ) : (
          <button
            className="primary"
            disabled={s.installing}
            onClick={() => post("fetch")}
          >
            {s.installing ? "正在准备…" : "下载模型 · 28 MB"}
          </button>
        )}
      </section>
      {s.enrolling ? (
        <section className="readingBox">
          <Wave live />
          <h2>
            {s.checkingVoice?"今天的天气很好，下午一起去公园散步。":"今天的天气很好。等下午开完会，我想沿着河边散散步，再去买一杯咖啡。"}
          </h2>
          <div className="progress">
            <i style={{ transform: "scaleX(" + s.progress + ")" }} />
          </div>
        </section>
      ) : (
        <>
          {s.hasVoice && <Row label="试说一句" help={s.voiceHint || ((s.inputDevice || "系统麦克风")+" · 仅核验，不写入、不更新声纹")}>
            <button className="secondary" disabled={busy||!s.modelReady} onClick={()=>post(s.microphone?"verifyVoice":"mic")}><Mic/>{s.microphone?"开始试说":"开启麦克风"}</button>
          </Row>}
          {!s.hasVoice && s.modelReady && s.platform === "mac" && (
            <button
              className="link"
              disabled={busy}
              onClick={() => openDialog({ kind: "import" })}
            >
              <Import />
              导入 noType 声纹
            </button>
          )}
          <Row
            label="声纹过滤"
            help={
              "只转写与你声纹匹配的片段，其他人插话时继续收音。"
            }
          >
            <Toggle
              label="声纹过滤"
              checked={s.protected}
              set={(v) => pref("protected", v)}
              disabled={busy || (!s.hasVoice && !s.protected)}
            />
          </Row>
          <div className="sub">
            <h2>匹配要求</h2>
          </div>
          <div className="choices">
            {["标准", "严格"].map((x, i) => (
              <button
                key={x}
                disabled={busy || !s.protected}
                aria-pressed={s.strict === !!i}
                onClick={() => pref("strict", !!i)}
              >
                {s.strict === !!i && (
                  <motion.i layoutId="strict" transition={spring} />
                )}
                <b>{x}</b>
                <small>
                  {i ? "提高匹配要求，可能漏掉较短的回答" : "逐段匹配，跳过他人说话和重叠部分"}
                </small>
                <span className="radio">{s.strict === !!i && <Check />}</span>
              </button>
            ))}
          </div>
          <footer className="privacy">
            <Lock />
            {"录音不保存。多人同时说话时，可能漏掉或误收部分内容。"}
            {s.hasVoice && (
              <button
                className="dangerText"
                disabled={busy}
                onClick={() => openDialog({ kind: "remove" })}
              >
                删除声纹
              </button>
            )}
          </footer>
        </>
      )}
    </>
  );
}
const styles = ["自然口吻","聊天短句","分点记录","技术指令","商务沟通"];
const writingSamples = {
  "自然口吻":"下午三点前把新版发给我，先别上线，等我确认。",
  "聊天短句":"下午三点前把新版发我，先别上线，等我确认",
  "分点记录":"- 下午三点前把新版发给我。\n- 先别上线，等我确认。",
  "技术指令":"下午三点前把新版发给我。\n先不要上线，等我确认。",
  "商务沟通":"请在下午三点前将新版发给我。暂不上线，等我确认。",
};
function Personalize({s}) {
  const p=s.profile || {}, choices=s.appChoices || [], packs=s.fields || [];
  const [pane,tab]=state(s.pane||"文风"), [app,select]=state(s.selectApp || s.entries.find(x=>x.appID)?.appID || "com.openai.codex");
  const [bulk,write]=state((p.jargon||[]).join("、"));
  const [adding,showSite]=state(false),[domain,editDomain]=state("");
  const host=domain.trim().toLowerCase();
  const valid=host.length<=253&&host.includes(".")&&host.split(".").every(x=>/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(x));
  const addSite=()=>{if(!valid||disabled)return; post("addSite",host);select("web:"+host);showSite(false);editDomain("");setConfirm("")};
  const [confirm,setConfirm]=state("");
  effect(()=>{if(s.selectApp){select(s.selectApp);tab("按应用")}},[s.selectApp]);
  const currentApp=choices.find(x=>x.id===app) || choices[0];
  const key=currentApp?.id, rule=p.rules?.[key] || {};
  const style=currentApp?.effective || s.writing;
  const disabled=s.active||s.enrolling;
  const change=(field,v)=>post("appRule",{app:key,style:rule.style||"",field:rule.field||"",localOnly:!!rule.localOnly,[field]:v});
  const switcher=(field,label)=><Toggle disabled={disabled} label={label} checked={p[field]} set={v=>pref(field,v)}/>;
  const list=Array.from(new Set(bulk.split(/[,，、；;\n]/).map(v=>v.trim()).filter(Boolean)));
  const invalid=list.length>32||list.some(x=>Array.from(x).length>40);
  const report=choices.filter(x=>x.count>0||x.learned?.length);
  const memories=currentApp?.learned||[];
  const historyOf=id=>{window.receive({learningScope:id});post("page","学习记录")};
  const chooseApp=id=>{select(id);tab("按应用");setConfirm("")};
  const sample=(name,local=false)=><div className="tone-sample">
    <small>{local?"仅在本机处理":name+" · 示例"}</small>
    <div>{local?"不调用 DeepSeek，保留本机识别、词典与排版。":writingSamples[name]}</div>
  </div>;
  return <div className="personal">
    <Heading title="文风与行业"/>
    <div className="tabs">
      {["文风","行业词","按应用","长段听写"].map(x=><button key={x} aria-pressed={pane===x} onClick={()=>{tab(x);setConfirm("")}}>
        {x}{x===pane&&<motion.i layoutId="profileTab" transition={spring}/>}
      </button>)}
    </div>
    <div key={pane} className="preference-body">
    {pane==="文风" ? <>
      <Row label="默认文风" help="用于没有单独设置的应用">
        <Pick label="默认文风" items={styles} value={s.writing} set={v=>pref("writing",v)} disabled={disabled}/>
      </Row>
      {sample(s.writing,s.mode==="本机听写")}
      <Row label="按应用调整" help="自然口吻下，聊天用短句，邮件用商务语气，开发工具保留指令结构。">
        {switcher("byApp","按应用调整")}
      </Row>
      <Row label="学习我的文风" help="按应用记住常说的短语。相同表达改三次后，听写会沿用你的说法。">
        {switcher("adapt","学习我的文风")}
      </Row>
      <Row label="归纳表达习惯" help={s.mode==="本机听写"?"本机听写期间暂停联网归纳。":"仅向 DeepSeek 发送去敏后的短语修改对，不附整句和应用名。"}>
        <Toggle label="归纳表达习惯" checked={!!s.semantic} disabled={disabled||!p.adapt} set={v=>pref("semantic",v)}/>
      </Row>
      <div className="sub"><h2>我的偏好</h2><button className="link" onClick={()=>historyOf(report[0]?.id||key)}>管理记录<ChevronRight size={14}/></button></div>
      {report.length?report.map(x=><button className="report-item" key={x.id} onClick={()=>historyOf(x.id)}>
        <b>{x.name}</b><span>{x.signals?.join(" · ")||"积累中"}</span><small>{x.count} 次修改</small><ChevronRight/>
      </button>):<div className="taste-empty">声纹核验通过后，在原输入框改字或在最近记录里纠正，就能积累偏好。</div>}
    </>:pane==="行业词"?<>
      <Row label="中英文混说" help="自动整理英文专名和缩写，如 Chat GPT、A P I → ChatGPT、API。">
        <Toggle label="中英文混说" disabled={disabled} checked={p.mixed!==false} set={v=>pref("mixed",v)}/>
      </Row>
      <div className="sub"><h2>常用领域</h2><small>可多选 · 已选 {p.fields?.length||0} 项</small></div>
      <div className="packs">{packs.map(({name,words})=>
        <button key={name} disabled={disabled} aria-pressed={p.fields?.includes(name)||false} onClick={()=>post("togglePack",name)}>
          <b>{name}</b><small>{words.slice(0,3).join("、")}</small>
          <i>{p.fields?.includes(name)&&<Check size={13}/>}</i>
        </button>)}</div>
      <div className="sub"><h2>我的专有词</h2><small>{list.length} / 32</small></div>
      <textarea value={bulk} disabled={disabled} rows={3} aria-label="我的专有词" placeholder="填入客户名、项目名或缩写，用顿号或换行隔开" onChange={e=>write(e.target.value)}/>
      <div className="save-words"><small role="status">{invalid?"最多 32 个词，每个不超过 40 字":"专有词仅用于本机识别。校对时会附上所选领域名称。"}</small>
        <button className="primary" disabled={disabled||invalid||JSON.stringify(list)===JSON.stringify(p.jargon||[])} onClick={()=>post("jargon",bulk)}>保存词表</button>
      </div>
    </>:pane==="按应用"?<>
      <div className="app-picker"><Pick label="选择应用" items={choices.map(x=>[x.id,x.name])} value={key} set={chooseApp} disabled={disabled}/>
        {<button className="link" disabled={disabled} aria-expanded={adding} onClick={()=>showSite(!adding)}>{!adding&&<Plus/>}{adding?"取消":"添加网站"}</button>}
        <button className="link" disabled={disabled} onClick={()=>post("pickApp")}><Plus/>添加应用</button>
      </div>
      {adding&&<div className="site-entry">
        <div><input aria-label="网站域名" autoFocus autoComplete="off" spellCheck={false} placeholder="github.com" value={domain} maxLength={253} onKeyDown={e=>{if(e.key==="Enter"&&!e.nativeEvent.isComposing){e.preventDefault();addSite()}if(e.key==="Escape")showSite(false)}} onChange={e=>editDomain(e.target.value)}/>
        <button className="primary" disabled={!valid||disabled} onClick={addSite}>添加</button></div>
        <p role="status">{host&&!valid?"只填完整域名，不带协议或路径。":"只匹配完整域名，子域名需单独添加。仅保留你添加的域名，不记录网址路径。"}</p>
      </div>}
      <Row label="文风" help={"当前 · "+style}>
        <Pick label="应用文风" items={[["auto","自动匹配"],["全局","跟随默认"],...styles]} value={rule.style||"auto"} disabled={disabled} set={v=>change("style",v==="auto"?"":v)}/>
      </Row>
      {sample(style,rule.localOnly||s.mode==="本机听写")}
      <Row label="优先领域" help={key?.startsWith("web:")?"只匹配当前域名":"只对这个应用生效"}>
        <Pick label="优先领域" items={[[ "all","跟随常用领域"],["无","不使用领域词"],...packs.map(x=>x.name)]} value={rule.field||"all"} disabled={disabled} set={v=>change("field",v==="all"?"":v)}/>
      </Row>
      <Row label={key?.startsWith("web:")?"此网站仅用本机":"此应用仅用本机"} help={key?.startsWith("web:")?"浏览器的离线限制始终优先。":"关闭该应用的联网处理。"}>
        <Toggle label={key?.startsWith("web:")?"此网站仅用本机":"此应用仅用本机"} disabled={disabled} checked={rule.localOnly} set={v=>change("localOnly",v)}/>
      </Row>
      {(!!currentApp?.count||memories.length>0)&&<Row label={currentApp.signals?.join(" · ")||"正在学习"} help={currentApp.count+" 次文风调整"}>
        <button className="link" onClick={()=>historyOf(key)}>管理记录<ChevronRight size={14}/></button>
      </Row>}
      {key?.startsWith("web:")&&<Row label="移除网站" help="同时清除这个网站的文风偏好。"><button className="link" disabled={disabled} onClick={()=>{if(confirm==="remove"+key){post("removeSite",key);select("com.openai.codex");setConfirm("")}else setConfirm("remove"+key)}}>{confirm==="remove"+key?"确认移除":"移除"}</button></Row>}
    </>:<>
      <Row label="单次时长" help="到时自动收尾。">
        <Pick label="单次时长" items={[5,10,15,25].map(n=>[String(n),n+" 分钟"])} value={String(p.minutes||15)} set={v=>pref("minutes",v)} disabled={disabled}/>
      </Row>
      <Row label="长段自动分段" help="按自然句末换段，已有换行会保留。">{switcher("autoParagraphs","长段自动分段")}</Row>
      <div className="tone-sample"><small>长段示例</small><div>今天先核对成片的曝光和白平衡，把原片和精修图分开保存。{p.autoParagraphs?"\n\n":""}下午一起看交付清单，等客户确认后再导出。</div></div>
      <div className="sub"><h2>中途换了窗口</h2></div>
      <p>如果目标输入框或光标改变，结果会留在「最近记录」里。{s.actions?.["粘贴上一条"] && "切回输入框，按 "+s.actions["粘贴上一条"]+" 可以重贴上一条。"}</p>
      <button className="link" onClick={()=>post("page","最近记录")}>查看最近记录<ChevronRight/></button>
    </>}
    </div>
  </div>
}
function Settings({ s }) {
  const [tab, setTab] = state(s.tabHint || "输入"),
    win = s.platform === "win";
  const choose = (label, field, items, disabled) => (
    <Pick
      {...{ label, items }}
      value={s[field]}
      set={(v) => pref(field, v)}
      disabled={disabled || s.active}
    />
  );
  effect(()=>{if(win&&s.tabHint==="关于") {setTab("关于");window.receive({tabHint:"输入"})}},[s.tabHint]);
  const switcher = (label, field, disabled = false) => (
    <Toggle
      label={label}
      checked={field==="liveCaption"&&s.protected?false:s[field]}
      set={(v) =>
        field === "remember" && !v
          ? openDialog({ kind: "forget" })
          : pref(field, v)
      }
      disabled={disabled || s.active}
    />
  );
  const keys = win
    ? ["·", "左 Ctrl", "右 Ctrl", "右 Alt"]
    : ["·", "左 Ctrl", "Fn", "右 ⌥"];
  return (
    <>
      <Heading title="设置" />
      <div className="tabs">
        {["输入", "快捷操作", "文字处理", "隐私", "关于"].map(
          (t) => (
            <button
              key={t}
              aria-pressed={tab === t}
              onClick={() => {
                setTab(t);
                if (s.capturing) post("cancelKey");
              }}
            >
              {t}
              {tab === t && <motion.i layoutId="tab" transition={spring} />}
            </button>
          ),
        )}
      </div>
      <motion.div
        key={tab}
        initial={{ opacity: 0, y: 4 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.16, ease }}
      >
        {tab === "关于" ? <>
          <div className="about-mark"><Logo/><div><h2>meo 语音输入</h2><small>版本 {s.version}</small></div>
            {<button className="secondary" disabled={s.active||s.checking} onClick={()=>post("checkUpdate")}><RefreshCw/>检查更新</button>}
          </div>
          {win && !!s.updateMessage && <Row label={s.updateMessage} help={s.nextVersion?"下载完成并验证签名后重新启动。":""}>
            {s.nextVersion&&!s.checking&&<button className="primary" disabled={s.active||s.enrolling} onClick={()=>openDialog({kind:"installUpdate"})}>下载并安装</button>}
          </Row>}
          {<Row label="自动检查更新" help="每天检查一次，安装前会征求你的同意。"><Toggle label="自动检查更新" checked={!!s.updateChecks} set={v=>post("updateChecks",v)}/></Row>}
          <Row label="使用引导" help="检查权限、试听示例或设置 DeepSeek。"><button disabled={s.active} className="secondary" onClick={()=>post("setup","open")}>重新查看</button></Row>
          <Row label="开源项目" help="查看源码、版本说明和问题反馈。"><button className="link" onClick={()=>post("project")}>GitHub<ArrowUpRight/></button></Row>
          </>:tab === "输入" ? (
          <>
            {s.microphone && s.micOptions && <Row label="输入麦克风" help="仅用于 meo 听写和声纹，不改变系统播放设备。"><MicPicker s={s}/></Row>}
            {win && !s.microphone && <Row icon={Mic} label="输入麦克风" help="未检测到输入设备，连接后会自动刷新。"><button className="secondary" onClick={()=>post("sound")}>声音设置<ArrowUpRight/></button></Row>}
            <Row
              label="听写快捷键"
              help={
                s.capturing
                  ? "按下新组合键，Esc 取消"
                  : s.key === "·"
                    ? "数字 1 左边的键，暂停快捷键后可输入原字符"
                    : "单独按修饰键触发听写"
              }
            >
              <button
                disabled={!s.connected || s.active}
                className="secondary"
                onClick={() => post(s.capturing ? "cancelKey" : "capture")}
              >
                <Keyboard />
                {s.capturing ? "取消录制" : "录制快捷键"}
              </button>
            </Row>
            <div className="keys">
              {[...new Set([...keys, s.key])].map((k) => (
                <button
                  disabled={s.capturing || s.active}
                  key={k}
                  onClick={() => keys.includes(k) && pref("key", k)}
                  aria-pressed={k === s.key}
                >
                  {k === s.key && (
                    <motion.i transition={spring} layoutId="keys" />
                  )}
                  <b>{k === "·" ? "·   /   " + String.fromCharCode(96) : k}</b>
                </button>
              ))}
            </div>
            <Row label="触发方式">
              <Segment
                label="触发方式"
                value={s.gesture}
                items={["点按切换", "按住说话", "长按或轻点"]}
                set={(v) => pref("gesture", v)}
                disabled={s.active}
              />
            </Row>
            <Row
              icon={Globe}
              label="识别语言"
              help={s.ready ? "本机识别资源已就绪" : win?modelState(s):"缺少本机识别资源"}
            >
              {!s.ready && (
                <button
                  disabled={s.downloading||s.preparing}
                  className="link"
                  onClick={() => post("language")}
                >
                  准备资源
                </button>
              )}
              {choose(
                "语言",
                "lang",
                win
                  ? [
                      ["auto", "自动检测"],
                      ["zh_CN", "中文"],
                      ["en_US", "英语"],
                      ["ja", "日语"],
                      ["ko", "韩语"],
                      ["yue", "粤语"],
                    ]
                  : [
                      ["zh_CN", "简体中文"],
                      ["zh_TW", "繁体中文"],
                      ["en_US", "英语（美国）"],
                    ],
                s.downloading||s.preparing,
              )}
            </Row>
            {(
              <Row
                icon={TextQuote}
                label="浮窗字幕"
                help={s.protected ? "已开启声纹过滤，听写时隐藏临时字幕。" : "边说边看，结束后以完整识别结果为准。"}
              >
                {switcher("实时字幕", "liveCaption", s.protected)}
              </Row>
            )}
            <Row icon={Volume2} label="提示音">
              {switcher("提示音", "chime")}
            </Row>
            <Row icon={Monitor} label="外观">
              <Segment
                label="外观"
                value={s.theme}
                set={(v) => pref("theme", v)}
                items={["跟随系统", "浅色", "深色"]}
              />
            </Row>
          </>
        ) : tab === "快捷操作" ? (
          <>
            {[
              ["粘贴上一条", "把最近一条结果写入当前光标位置", Copy],
              ["语音翻译", "再按一次结束，将译文写入原输入框", Globe],
              ["语音提问", "再按一次结束，在听写页查看回答", AudioLines],
            ].map(([name, help, Symbol]) => {
              const recording = s.capturing && s.capturingAction === name;
              const key = s.actions?.[name];
              return (
                <Row
                  key={name}
                  label={name}
                  icon={Symbol}
                  help={recording ? "按下新的组合键，Esc 取消" : help}
                >
                  <button
                    className="secondary"
                    disabled={
                      !s.connected || s.active || (s.capturing && !recording)
                    }
                    aria-label={"设置" + name + "快捷键"}
                    onClick={() =>
                      post(recording ? "cancelKey" : "capture", name)
                    }
                  >
                    <Keyboard />
                    {recording ? "取消录制" : key || "设置快捷键"}
                  </button>
                  {key && (
                    <Icon
                      icon={X}
                      label={"停用" + name}
                      disabled={s.capturing || s.active}
                      onClick={() => post("disableAction", name)}
                    />
                  )}
                </Row>
              );
            })}
            <Row label="翻译为" icon={TextQuote}>
              {choose("翻译为", "translation", [
                ["english", "英语"],
                ["chinese", "简体中文"],
                ["japanese", "日语"],
                ["korean", "韩语"],
              ])}
            </Row>
            <Row
              icon={Lock}
              label={
                s.mode === "本机听写"
                  ? "本机听写模式下不可翻译或提问"
                  : "翻译和提问使用 DeepSeek"
              }
              help="仅发送这次口述的转写文字，不读取聊天记录。按 Esc 取消。"
            />
          </>
        ) : tab === "文字处理" ? (
          <>
            <Row
              label="整理方式"
              help={
                s.mode === "智能整理"
                  ? (s.platform === "mac" ? "短句直出，长句、疑似错词和改口交给 DeepSeek 校对" : "短句直出，改口、重复与长段按需整理")
                  : s.mode === "本机听写"
                    ? "本机识别和词典替换"
                    : "每句话都会交给 DeepSeek"
              }
            >
              {choose("整理方式", "mode", modes)}
            </Row>
            <Row label="表达风格" help="仅在使用 DeepSeek 时生效">
              {choose(
                "表达风格",
                "writing",
                styles,
                s.mode === "本机听写",
              )}
            </Row>
            {<Row label="文风与行业" help="按应用调整语气、专业词和长段设置"><button className="link" onClick={()=>post("page","文风与行业")}>管理偏好<ChevronRight/></button></Row>}
            <Row
              icon={KeyRound}
              label="DeepSeek"
              help={s.saved ? (s.mode==="本机听写"?"密钥已保存，切换整理方式后生效":"密钥已保存在本机") : "可选，添加自己的 API Key 后选择整理方式"}
            >
              {(
                <button
                  disabled={s.active}
                  className="secondary"
                  onClick={() => openDialog({ kind: "key" })}
                >
                  {s.saved ? "更换密钥" : "添加密钥"}
                </button>
              )}
              {s.saved && (
                <button
                  className="dangerText"
                  disabled={s.active}
                  onClick={() => openDialog({ kind: "unkey" })}
                >
                  移除
                </button>
              )}
            </Row>
            <p className="privacy">
              <Lock />
              只发送需要整理的转写文字，按用量计费。超时或校验失败时保留原文。
            </p>
          </>
        ) : (
          <>
            {!win && s.microphone && <Row icon={Mic} label="系统声音设置" help={s.inputDevice || "系统默认麦克风"}>
              <button className="link" onClick={()=>post("sound")}>打开设置<ArrowUpRight/></button>
            </Row>}
            <Row icon={Mic} label="麦克风" help="只在听写、录入声纹或试说时开启">
              <button className="link" onClick={() => post("mic")}>
                {win
                  ? s.microphone
                    ? "检测到输入设备"
                    : "未检测到麦克风"
                  : s.microphone
                    ? "已开启"
                    : "去开启"}
                <ArrowUpRight />
              </button>
            </Row>
            <Row
              icon={Keyboard}
              label={win ? "全局听写键" : "辅助功能"}
              help="快捷键与输入框写入"
            >
              {s.connected ? (
                <span className="good">已开启</span>
              ) : (
                <button className="link" onClick={() => post("access")}>
                  去开启
                </button>
              )}
            </Row>
            <Row icon={Fingerprint} label="声纹过滤">
              <button className="link" onClick={() => post("page", "我的声纹")}>
                {s.protected ? "已开启" : "未开启"}
                <ChevronRight />
              </button>
            </Row>
            <Row
              icon={History}
              label="保存最近记录"
              help="最多保留 50 条，关闭后退出即清空"
            >
              {switcher("保存记录", "remember")}
            </Row>
            <p className="privacy">
              <Lock />
              不保存录音。部分应用需要通过剪贴板写入，剪贴板历史工具可能保留文字。
            </p>
          </>
        )}
      </motion.div>
    </>
  );
}
const confirmations = {
  installUpdate:["安装新版本？","下载并验证后重启 meo，保留个人配置。未开启本机保存的临时记录会在退出时清空。","下载并重启"],
  importTerms:["导入 noType 词库？","仅在本机读取词典。可信的错听写法会自动纠正，其余作为识别提示。保留已有词条，导入后可撤销。","确认导入"],
  undoImport:["撤销 noType 词库导入？","移除所有从 noType 导入的词条。手动编辑过的词条会保留，原词库不变。","确认撤销"],
  clear: ["清空最近记录？", "不会修改已经输入其他应用的文字。", "清空"],
  delete: ["删除这条内容？", "删除后无法恢复。", "删除"],
  remove: [
    "删除本机声纹？",
    "同时关闭过滤，其他应用的声纹不受影响。",
    "删除声纹",
  ],
  import: [
    "导入 noType 声纹？",
    "仅复制特征至本机钥匙串并开启过滤，不会读取历史录音。",
    "导入并开启",
  ],
  enroll: [
    "重新录入声纹？",
    "录入成功后替换原声纹，录入时请独自朗读。",
    "开始录入",
  ],
  forget: [
    "关闭记录保存？",
    "本机历史文件将删除，当前列表保留到退出。",
    "关闭保存",
  ],
  unkey: ["移除密钥？", "恢复本机听写。", "移除"],
  about: [
    "声纹如何工作",
    "短句、噪声、录音回放或多人同时说话可能导致误判。声纹只用于辅助听写，不能用于身份认证。",
    "知道了",
  ],
};
// Bound the diff to a short utterance. Longer transcriptions stay selectable as plain text.
function Highlight({before, after}) {
  if(!before || before===after || before.length*after.length > 150000) return after;
  const a=Array.from(before), b=Array.from(after);
  const lengths=Array.from({length:a.length+1},()=>new Uint16Array(b.length+1));
  for(let i=a.length-1;i>=0;i--) for(let j=b.length-1;j>=0;j--)
    lengths[i][j]=a[i]===b[j]?1+lengths[i+1][j+1]:Math.max(lengths[i+1][j],lengths[i][j+1]);
  const out=[];
  let i=0,j=0;
  while(j<b.length){
    if(a[i]===b[j]){out.push(b[j++]);i++}
    else if(i<a.length && lengths[i+1][j]>=lengths[i][j+1]) i++;
    else {out.push(<mark key={j}>{b[j]}</mark>);j++}
  }
  return out;
}
function Trace({d, restore}) {
  const local=d.local || d.raw;
  const result=d.originalOutput || d.text;
  const stages=[["识别原文",d.raw]];
  if(local !== d.raw) stages.push(["本机纠正",local]);
  if(d.candidate) stages.push([d.source==="保留原文"?"DeepSeek · 未采用":"DeepSeek 校对",d.candidate]);
  if(stages.at(-1)[1] !== result) stages.push(["当时的结果",result]);
  if(d.review?.recheckText) stages.push(["重新校对 · "+d.review.recheckMS+" 毫秒",d.review.recheckText]);
  return <>
    <div className="trace-head">
      <span>{[d.app,d.receipt,d.verified && "声纹通过"].filter(Boolean).join(" · ") || "处理记录"}</span>
      <span>停止后 {d.ms} 毫秒{d.cloudMS >= 0 ? " · DeepSeek "+d.cloudMS+" 毫秒" : ""}</span>
    </div>
    {d.verified && (d.skipped>0 || d.overlap>0) && <div className="turn-note"><ShieldCheck size={14}/>已跳过不匹配或不确定的声音{d.overlap>0&&<span>重叠约 {Math.max(.1,d.overlap/1000).toFixed(1)} 秒</span>}</div>}
    {d.timing?.kept>0 && <div className="turn-note"><ShieldCheck size={14}/>
      {d.timing.skipped || d.timing.overlap ? "已跳过不匹配或不确定的声音" : "已按声纹筛选"}
      {d.timing.overlap>0 && <span>重叠约 {Math.max(0.1,d.timing.overlap/1000).toFixed(1)} 秒</span>}
    </div>}
    {d.timing?.asr!=null && <details className="timings">
      <summary>分段耗时</summary>
      <dl>{[["首个音频包",d.timing.first],["首条字幕",d.timing.firstCaption],["收音时长",d.timing.capture],["停止后转写",d.timing.asr],
        ["声纹处理（并行）",d.timing.speaker],[d.timing.kept||current.platform==="win"?"停止后筛选":"声纹额外等待",d.timing.gate],["DeepSeek",d.cloudMS],["写入与核对",d.timing.write]]
        .filter(([,ms])=>ms!=null && ms>=0).map(([name,ms])=><div key={name}><dt>{name}</dt><dd>{ms} 毫秒</dd></div>)}</dl>
    </details>}
    <div className="stages">
      {stages.map(([label,value],i)=><section key={label}>
        <div><small>{label}</small>
        <button type="button" onClick={()=>restore(value)}>采用此版</button></div>
        <p><Highlight before={stages[i-1]?.[1]} after={value}/></p>
      </section>)}
    </div>
    <div className="trace-head">
      <span role="status">{d.review?.error || (d.review?.recheckText ?"校对完成，可采用或保留原文": (d.cloudMS>=0?"DeepSeek · ":"")+(d.reason || d.source))}</span>
      {current.mode!=="本机听写" && !current.profile?.rules?.[d.browserID]?.localOnly && !current.profile?.rules?.[d.appID]?.localOnly && !d.localOnly && d.receipt && ["智能整理","本机","保留原文"].includes(d.source) &&
        <button type="button" className="link" disabled={d.waiting} onClick={()=>{
          openDialog(v=>({...v,waiting:true,review:null}));
          post("recheck",{id:d.id});
        }}>{d.waiting?"校对中…":"用 DeepSeek 重新校对"}</button>}
    </div>
  </>
}
function Sheet({ d, close }) {
  const k = d.kind,
    c = confirmations[k],
    edit = k === "edit",
    key = k === "key",
    isTerm = k === "term";
  const [a, setA] = state(d.heard || ""),
    [b, setB] = state(d.written || d.text || ""),
    [learn, setLearn] = state([]);
  effect(()=>()=>{if (edit)post("cancelRecheck",{id:d.id})},[d.id]);
  const suggestions = d.forText === b.trim() ? d.suggestions || [] : [];
  function change(text) {
    setB(text);
    setLearn([]);
  }
  effect(()=>{
    if (!edit || b.trim()===d.text) return;
    const t=setTimeout(()=>post("suggest",{id:d.id,written:b.trim()}),140);
    return ()=>clearTimeout(t);
  },[b,d.id]);
  const title =
    c?.[0] ||
    (key
      ? "DeepSeek API Key"
      : edit
        ? "对照与纠正"
        : (d.id ? "编辑" : "新建") + (isTerm ? "词条" : "短语"));
  let enabled = key ? Boolean(b.trim()) && !/\s/.test(b.trim()) : !!c || ((a.trim() || (isTerm && d.id && !d.heard) || edit || key) && b.trim());
  function submit(e) {
    e.preventDefault();
    if (!enabled) return;
    if (k !== "about")
      post(
        k,
        c
          ? { id: d.id, target: d.target }
          : { id: d.id, heard: a.trim(), written: b.trim(), learnPairs:suggestions.filter((_,i)=>learn.includes(i)) },
      );
    close();
  }
  return (
    <Dialog.Root open onOpenChange={(v) => !v && close()}>
      <Dialog.Portal>
        <Dialog.Overlay className="overlay" />
        <Dialog.Content className={edit?"dialog correction":"dialog"} aria-describedby={undefined}>
          <form onSubmit={submit}>
            <Dialog.Title>{title}</Dialog.Title>
            {c ? (
              <p>{c[1]}</p>
            ) : key ? (
              <><input
                autoComplete="off"
                type="password"
                aria-label="DeepSeek API Key" placeholder="输入自己的 DeepSeek API Key"
                value={b}
                onChange={(e) => setB(e.target.value)}
              />{<button type="button" className="link" onClick={()=>post("keyWebsite")}>在 DeepSeek 获取密钥<ArrowUpRight/></button>}</>
            ) : (
              <>
                {edit ? (
                  <Trace d={d} restore={change}/>
                ) : (
                  <label>
                    {isTerm ? (d.id && !d.heard ? "听到的词（留空仅作提示）" : "听到的词") : "说出的口令"}
                    <input
                      maxLength={50}
                      value={a}
                      onChange={(e) => setA(e.target.value)}
                    />
                  </label>
                )}
                <label>
                  {edit ? "修正后的文字" : isTerm ? "正确写法" : "展开内容"}
                  <textarea
                    maxLength={isTerm ? 100 : edit ? 16000 : 2000}
                    rows={isTerm ? 2 : edit ? 3 : 4}
                    value={b}
                    onChange={(e)=>change(e.target.value)}
                  />
                </label>
                {edit && suggestions.length > 0 && (
                  <div className="learn-words">
                    <small>选中要记入个人词典的改动</small>
                    {suggestions.map(({heard,written},i)=>
                      <button type="button" key={heard} aria-pressed={learn.includes(i)}
                        onClick={()=>setLearn(xs=>xs.includes(i)?xs.filter(n=>n!==i):[...xs,i])}>
                        <span>{heard}</span><ArrowRight size={14}/><b>{written}</b>
                        {learn.includes(i)?<Check size={16}/>:<Plus size={16}/>}
                      </button>)}
                  </div>
                )}
              </>
            )}
            <footer>
              {k !== "about" && (
                <button type="button" className="secondary" onClick={close}>
                  取消
                </button>
              )}
              <button
                disabled={!enabled}
                className={
                  "primary " +
                  (["clear", "delete", "remove", "forget", "unkey", "undoImport"].includes(k)
                    ? "danger"
                    : "")
                }
              >
                {c?.[2] || (edit ? (learn.length ? "记住并复制" : "保存并复制") : "保存")}
              </button>
            </footer>
          </form>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}
function FirstRun({s}) {
  const win=s.platform==="win"
  const [played,setPlayed]=state(false)
  const [step,go]=state(0)
  const sample=s.demo && played
  const busy=s.active || s.enrolling
  const canSpeak=s.microphone && s.ready && s.inputDevice!=="未检测到输入设备"
  const exit=()=>post("setup","home")
  const stages=["准备听写","试一试","文字整理"]
  const failed=played && s.phase==="failure"
  const text=failed ? s.message : sample && s.preview ? s.preview : "今天下午三点，把新版发给我。"
  function demo(){setPlayed(true);post("demo")}
  return <div className={win?"workspace welcome win":"workspace welcome"}>
    <section aria-label="使用引导">
      <div className="welcome-top"><div className="brand"><Logo/><b>meo</b></div>
        <div className="guide-steps">{stages.map((name,i)=><button key={name} disabled={busy} aria-current={step===i?"step":undefined} onClick={()=>go(i)}>{name}</button>)}</div>
        <button className="link" onClick={exit} disabled={busy}>跳过引导</button>
      </div>
      <div className="welcome-scene">
        <Dusk/>
        <div><h1>{["说话就能打字","听听这句话","按你的习惯整理"][step]}</h1>
        <p>{[win?"按一下听写键，再按一次把文字写到光标处。":"从一句话开始，声音留在这台 Mac 上。","先用示例看看听写效果，不打开麦克风。","只用本机听写，也能随时开始。"][step]}</p></div>
      </div>
      <motion.div className="walk" key={step} initial={{opacity:0,y:3}} animate={{opacity:1,y:0}} transition={{duration:.16}}>
        {step===0?<><Row icon={Mic} label="麦克风" help={s.microphone?"选择听写与声纹使用的输入设备。":win?"未检测到输入设备。连接麦克风后会自动刷新。":"允许 meo 在你主动听写时收音。"}>
          {s.microphone && s.micOptions ? <MicPicker s={s}/> : <button className="secondary" onClick={()=>post("mic")}>{win?"打开声音设置":"允许麦克风"}</button>}
        </Row>
        <Row icon={Keyboard} label={win?<>听写键 <kbd>{s.key}</kbd></>:"辅助功能"} help={win?(s.key==="·"?"在数字 1 左边，可在设置中更改。":"可在设置中更改快捷键或触发方式。"):"用全局快捷键开始听写，把结果写到其他应用的光标处。"}>
          {s.connected?<span className="good"><CheckCircle2/> 已开启</span>:<button className="secondary" onClick={()=>post("access")}>{win?"重新连接":"打开系统设置"}<ArrowUpRight/></button>}
        </Row>
        <Row icon={Globe} label="本机识别" help={s.ready?"语言资源已就绪，可在设置里切换语言。":win?modelState(s):"需要系统语音资源，下载后可离线使用。"}>
          {s.ready?<span className="good"><CheckCircle2/> 已就绪</span>:<button disabled={s.downloading||s.preparing} className="secondary" onClick={()=>post("language")}>{win?(s.modelError?"重试":"正在准备…"):s.downloading?"正在下载…":"准备语言资源"}</button>}
        </Row>
        {win&&!s.ready&&s.preparing&&s.modelPercent>=0&&<progress aria-label="模型下载进度" max="100" value={s.modelPercent} style={{width:"100%",accentColor:"var(--accent)",height:5}}/>}
        </>:step===1?<><div className="sample-line" aria-live="polite">
          <small>{failed?"试听失败":busy?"正在听写":sample&&s.preview?"本机识别结果":"示例原文"}</small><p>{text}</p>
          <button className="secondary" disabled={busy&&!sample||s.downloading||s.preparing} onClick={()=>busy?post("cancel"):s.ready?demo():post("language")}>
            {busy?<Square/>:<Volume2/>}{busy?"停止示例":s.downloading?"正在下载…":!s.ready?(win?(s.modelError?"重试":"正在准备…"):"准备语言资源"):failed?"重试":played?"再听一次":"试听示例"}</button>
          </div><Row icon={Keyboard} label={<>听写键 <kbd>{s.key}</kbd></>} help={!canSpeak?"目前仅能试听。请先确认麦克风和本机识别已就绪。":!s.connected?(win?"可在 meo 内听写，或返回上一步重新连接听写键。":"可在 meo 内听写。跨应用输入需要开启辅助功能。"):s.paused?"听写键已暂停，可在首页左下角恢复。":s.gesture==="按住说话"?"在输入框里按住听写键说话，松开后输入。":("在输入框里按一次开始，再按一次写入。"+(s.key==="·"?"这个键在数字 1 左边。":""))}/>
        </>:<>
          <Row icon={KeyRound} label="DeepSeek 校对" help={s.saved?(s.mode==="本机听写"?"已保存。选择智能整理或每句整理后生效。":win?"密钥已由当前 Windows 账户加密保存。":"密钥已存入这台 Mac 的钥匙串。"):"可选。使用自己的 API Key，按量付费。"}>
            <button className="secondary" onClick={()=>openDialog({kind:"key"})}>{s.saved?"更换密钥":"添加密钥"}</button>
          </Row>
          <Row icon={PenLine} label="整理方式" help={s.mode==="本机听写"?"本机识别和词典纠正，不向 DeepSeek 发送文字。":s.mode==="每句整理"?"每句话的文字都交给 DeepSeek 校对。":"短句直接输入，长句和疑似错词按需校对。"}>
            {s.saved?<Pick label="整理方式" value={s.mode} items={modes} set={v=>pref("mode",v)}/>:<span>本机听写</span>}
          </Row>
          <Row icon={Fingerprint} label="声纹过滤" help="在「我的声纹」中录入，减少周围人说话的干扰。"><span>{s.protected?"已开启":"可稍后设置"}</span></Row>
        </>}
      </motion.div>
      <div className="welcome-foot">
        {step>0 && <button className="quiet" disabled={busy} onClick={()=>go(step-1)}><ChevronLeft/>上一步</button>}
        <small>{win&&!s.ready?(step===0?(s.modelError?"可改用完整离线包。":"可以继续设置，模型会在后台准备。"):modelState(s)):step===0?(!canSpeak?"可以先试听示例，稍后再开启。":s.connected?"可以在其他应用里听写了。":"暂时只能在 meo 里听写。"):step===2&&!s.saved?"以后可在「设置 → 文字处理」添加密钥。":""}</small>
        <button disabled={busy} className="primary" onClick={()=>step===2?exit():go(step+1)}>{step===2?"进入听写":"继续"}<ArrowRight/></button>
      </div>
    </section>
  </div>
}
function Studio() {
  const [s, set] = state(current),
    [dialog, show] = state(null),
    [note, hint] = state("");
  dispatch = set;
  openDialog = show;
  toast = (v) => {
    hint(v);
    clearTimeout(timer);
    timer = setTimeout(() => hint(""), 2400);
  };
  effect(() => {
    post("ready");
    function key(e) {
      if (e.key === "Escape" && !document.querySelector("[role=dialog]")) {
        if (current.enrolling) post("abort");
        else if (current.capturing) post("cancelKey");
        else if (current.active || current.trialArmed) post("cancel");
      }
    }
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, []);
  const i = pages.indexOf(s.page);
  return (
    <MotionConfig reducedMotion="user">
      {s.setup && (!s.active || s.demo) ? <FirstRun s={s}/> : <Workspace s={s} post={post} Logo={Logo}>
      <main data-page={s.page}>
        <div className="page" key={s.page}>
          {i === 0 ? (
            <Home s={s} />
          ) : i === 7 ? (
            <Learning s={s} post={post} Heading={Heading} Pick={Pick} Segment={Segment}/>
          ) : i === 6 ? (
            <Personalize s={s}/>
          ) : i === 5 ? (
            <Settings s={s} />
          ) : i === 4 ? (
            <Voice s={s} />
          ) : (
            <Collection s={s} index={i} />
          )}
        </div>
      </main>
      </Workspace>}
      {dialog && <Sheet d={dialog} close={() => show(null)} />}
      <AnimatePresence>
        {note && (
          <motion.div
            role="status"
            className="toast"
            key={note}
            initial={{ y: 8, opacity: 0 }}
            animate={{ y: 0, opacity: 1 }}
            exit={{ y: 3, opacity: 0 }}
            transition={{ duration: 0.15 }}
          >
            {note}
          </motion.div>
        )}
      </AnimatePresence>
    </MotionConfig>
  );
}
createRoot(document.getElementById("root")).render(<Studio />);
