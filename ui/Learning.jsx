import React,{useState} from "react";
import {ArrowRight,ChevronLeft,ChevronRight,Settings2,Sprout,Search,AudioLines,PenLine} from "lucide-react";

export function Learning({s,post,Heading,Pick,Segment}){
  const choices=s.appChoices||[],[scope,select]=useState(s.learningScope||"*");
  const [confirm,ask]=useState(""),[filter,setFilter]=useState("全部"),[q,search]=useState(""),[offset,move]=useState(0);
  const items=choices.flatMap(app=>(app.learned||[]).map(e=>({...e,app:app.id,name:app.name})));
  const active=choices.find(x=>x.id===scope);
  const visible=items.filter(x=>(!active||x.app===scope)&&
    (filter==="全部"||(filter==="表达修改"?x.from:!x.from))&&(x.from+x.to+x.name).toLowerCase().includes(q.trim().toLowerCase()));
  const page=Math.min(Math.max(0,Math.ceil(visible.length/8)-1),offset);
  const busy=s.active||s.enrolling, enabled=!!s.profile?.adapt;
  const choose=value=>{select(value);move(0);ask("")};
  const settings=()=>{window.receive({pane:"文风",selectApp:"",learningScope:"*"});post("page","文风与行业")};
  function forget(id,app) {
    if(confirm!==id){ask(id);return}
    if(id==="all")post("forgetStyle",app);else post("forgetExpression",{id,app});
    ask("")
  }
  return <>
    <Heading title="学习记录">
      <Pick label="查看应用" items={[["*","全部应用"],...choices.map(x=>[x.id,x.name])]} value={active?.id||"*"} set={choose}/>
      <button className="quiet" onClick={settings}><Settings2/>{enabled?"学习设置":"学习已暂停"}</button>
    </Heading>
    <div className="learning-note">
      <p>{active?.signals?.length?active.signals.join(" · "):"同一应用中，改过三次的说法会沿用。常说的短语只辅助识别。"}</p>
      {active&&(active.count>0||active.learned?.length>0)&&<button className="reset-link" disabled={busy} onClick={()=>forget("all",scope)}>{confirm==="all"?"确认清除本应用偏好":"重置本应用"}</button>}
    </div>
    <div className="memory-layout">
      <div className="paper">
        <div className="memory-filters">
          <Segment label="学习类型" items={["全部","表达修改","常说短语"]} value={filter} set={v=>{setFilter(v);move(0)}} id="habit-filter"/>
          <label className="memory-search"><Search/><input value={q} onChange={e=>{search(e.target.value);move(0)}} aria-label="搜索短语" placeholder="搜索短语"/></label>
        </div>
        {visible.length>0?<div className="memory-table">
          <div className="memory-row captions"><span>表达</span><span>来源</span><span>状态</span><span>操作</span></div>
          {visible.slice(page*8,page*8+8).map(h=><div className="memory-row" key={h.id}>
            <div className="wording">{h.from&&<><span>{h.from}</span><ArrowRight/></>}<b>{h.to}</b></div>
            <span className="source-name" title={h.name}>{h.name}</span>
            <span className="habit-state" data-active={h.active}>{!h.from?"识别提示":h.accepted?"手动采用":h.active?"已沿用":h.tone==="存疑"?"待确认":"积累中"}<small>{h.count} 次{h.tone&&h.tone!=="存疑"?" · "+h.tone:""}</small></span>
            <div className="row-controls">
              {!h.active&&h.from&&<button disabled={busy||!enabled} onClick={()=>post("acceptExpression",{app:h.app,id:h.id})}>采用</button>}
              <button disabled={busy} onClick={()=>forget(h.id,h.app)}>{confirm===h.id?"确认忘记":"忘记"}</button>
            </div>
          </div>)}
          {visible.length>8&&<div className="habit-pages"><button disabled={!page} onClick={()=>move(page-1)} aria-label="上一页"><ChevronLeft/></button><span>{page+1} / {Math.ceil(visible.length/8)}</span><button disabled={page*8+8>=visible.length} onClick={()=>move(page+1)} aria-label="下一页"><ChevronRight/></button></div>}
        </div>:<div className="resting"><Sprout/><h2>{q?"没有匹配的短语":!enabled?"学习已暂停":"还没有学习记录"}</h2>
          <p>{q?"换个词试试":!s.protected?"开启声纹过滤后，才会学习你的表达。":"听写后在原处修改，或在最近记录中纠正。"}</p>
          {!q&&<button className="secondary" onClick={()=>!enabled?settings():post("page",!s.protected?"我的声纹":s.entries.length?"最近记录":"听写")}>{!enabled?"学习设置":!s.protected?"我的声纹":s.entries.length?"查看最近记录":"去听写"}</button>}
        </div>}
      </div>
    </div>
  </>
}
