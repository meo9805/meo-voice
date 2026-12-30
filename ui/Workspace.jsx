import React, {useState, useEffect, useRef} from "react";
import * as Toolbar from "@radix-ui/react-toolbar";
import * as Dialog from "@radix-ui/react-dialog";
import {motion} from "motion/react";
import {AudioLines, History, BookOpen, TextQuote, Fingerprint, Settings2, PenLine, Sprout, Search, ChevronRight, Sun,Moon,Keyboard, CornerDownLeft, Pause, Play} from "lucide-react";

const links=[
  ["听写",AudioLines,"语音 输入 麦克风 试写","#da9673"],
  ["最近记录",History,"历史 纠正 复制 重新校对","#8daed2"],
  ["学习记录",Sprout,"学习 偏好 常说 修改 习惯 忘记","#93bf8a"],
  ["个人词典",BookOpen,"错词 同音字 词库","#b39ace"],
  ["快捷短语",TextQuote,"口令 模板","#d6ab76"],
  ["文风与行业",PenLine,"场景 应用 网站 行业词 混说 长段 时长","#87babf"],
  ["我的声纹",Fingerprint,"录入 试说 保护 安全","#d48e90"],
  ["设置",Settings2,"主题 快捷键 快捷操作 麦克风 权限 选项","#aaa9a3"]
];

export function Workspace({s,post,Logo,children}) {
  const mac=s.platform==="mac", items=links.filter(x=>mac||!["文风与行业","学习记录"].includes(x[0]));
  const [open,setOpen]=useState(false),[query,setQuery]=useState(""),[selected,select]=useState(0);
  const results=items.filter(([p,_,tags])=>(p+tags).includes(query.trim()));
  const list=useRef(null);
  function navigate(page){setOpen(false);post("page",page)}
  function search(){setQuery("");select(0);setOpen(true)}
  useEffect(()=>{
    function onKey(e) {
      if(e.key.toLowerCase()==="k"&&(e.metaKey||e.ctrlKey)&&!document.querySelector("[role=dialog]")){
        e.preventDefault();search()
      }
    }
    window.addEventListener("keydown",onKey);
    return ()=>window.removeEventListener("keydown",onKey)
  },[]);
  useEffect(()=>{if(open)select(0)},[items.length]);
  useEffect(()=>{list.current?.children[selected]?.scrollIntoView({block:"nearest"})},[selected,open]);
  const issue=s.inputDevice==="未检测到输入设备"?"sound":!s.microphone?"mic":!s.connected?"access":!s.ready?"language":"pause";
  return <div className={"workspace "+(mac?"mac":"win")}>
    <aside className="rail">
      <div className="brandline"><button className="brand" aria-label="返回听写" onClick={()=>navigate("听写")}><Logo/><b>meo</b></button>
      <button className="find" aria-label="查找功能" title={mac?"查找功能  ⌘K":"查找功能  Ctrl K"} onClick={search}><Search/></button></div>
      <Toolbar.Root className="primary-nav" aria-label="主导航" orientation="vertical">
        {items.map(([name,Icon])=><React.Fragment key={name}>
          {name==="个人词典"&&<small>个性化</small>}
          {name==="设置"&&<div className="stretch"/>}
          <Toolbar.Button className="destination" aria-label={name} aria-current={s.page===name?"page":undefined} onClick={()=>navigate(name)}>
            {s.page===name&&<motion.i transition={{duration:.16,ease:[.2,.8,.2,1]}} layoutId="route-line"/>}
            <Icon/><span>{name}</span>
            {name==="我的声纹"&&s.protected&&<i className="guard" aria-hidden="true"/>}
          </Toolbar.Button>
        </React.Fragment>)}
      </Toolbar.Root>
      <div className="utility">
        <button className="health" disabled={s.active} onClick={()=>post(issue)} title={s.paused?"恢复听写键":"暂停听写键"}>
          <i data-ok={!s.paused&&issue==="pause"}/>{s.active?(s.phase==="recording"?"正在听写":"正在处理"):s.paused?"已暂停":({sound:"检查设备",mic:"开启麦克风",access:"检查快捷键",language:"准备语言",pause:"听写就绪"})[issue]}
          {s.paused?<Play/>:<Pause/>}
        </button>
        <button className="find" aria-label="切换明暗外观" title="切换明暗外观" onClick={()=>post("pref",{field:"theme",value:document.documentElement.dataset.theme==="深色"?"浅色":"深色"})}><Sun className="to-light"/><Moon className="to-dark"/></button>
      </div>
    </aside>
    {children}
    <Dialog.Root open={open} onOpenChange={setOpen}>
      <Dialog.Portal><Dialog.Overlay className="overlay"/><Dialog.Content className="jump-menu" aria-describedby={undefined}>
        <Dialog.Title className="sr-only">查找功能</Dialog.Title>
        <label><Search/><input aria-label="查找功能" placeholder="输入功能名，如声纹、行业词" value={query}
          onChange={e=>{setQuery(e.target.value);select(0)}} onKeyDown={e=>{
            if(e.nativeEvent.isComposing||!results.length)return;
            if(e.key==="Enter"){e.preventDefault();navigate(results[selected][0])}
            if(["ArrowUp","ArrowDown"].includes(e.key)){e.preventDefault();select((selected+(e.key==="ArrowDown"?1:-1)+results.length)%results.length)}
          }}/><kbd>Esc</kbd></label>
        <div ref={list}>{results.map(([p,Icon],i)=><button key={p} data-on={i===selected} onMouseMove={()=>select(i)} onClick={()=>navigate(p)}><Icon/>{p}{i===selected?<CornerDownLeft/>:<ChevronRight/>}</button>)}
          {!results.length&&<p>没有找到匹配的功能</p>}</div>
      </Dialog.Content></Dialog.Portal>
    </Dialog.Root>
  </div>
}

export function Shortcuts({s,post,busy}){
  return <button className="shortcuts" aria-label="自定义快捷键" title="自定义快捷操作" disabled={busy} onClick={()=>post("page",s.platform==="mac"?"快捷操作":"设置")}><Keyboard/>快捷键</button>
}
