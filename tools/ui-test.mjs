import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
import { mkdirSync } from "node:fs";
import assert from "node:assert/strict";
const { chromium } = await import(process.env.TEST_PLAYWRIGHT || "playwright");
const browser = await chromium.launch({ channel: "chrome", headless: true });
const dir = resolve(".build/ui-test");
mkdirSync(dir, { recursive: true });
const profile = {
  ready: true,
  microphone: true, inputDevice:"蓝牙耳机",micUID:"",micOptions:[{uid:"bt",name:"蓝牙耳机"},{uid:"usb",name:"USB audio CODEC"}],canImportWords:true,
  connected: true,
  protected: true,
  hasVoice: true,
  strict: false,
  theme: "深色",
  mode: "智能整理",
  saved:true,version:"1.11.0", updateChecks:true,
  semantic: true,
  actions: {"语音提问":"⌃⌥J","语音翻译":"⌃⌥T","粘贴上一条":"⌃⌘V"},
  translation: "english",
  profile:{fields:["摄影修图","软件开发"],jargon:[],rules:{},minutes:15,adapt:true,byApp:true,autoParagraphs:true},
  appChoices:[{id:"com.openai.codex",name:"Codex",effective:"技术指令",count:3,signals:["按句分段"]},{id:"im",name:"信息",effective:"聊天短句"}],
  fields:["摄影修图","短视频直播","软件开发","产品设计","销售运营","招聘人事","财务商务","教育培训"].map((name,i)=>({name,words:[["精修图","精修","重构图"],["口播","分镜","运镜"],["Codex","Claude","DeepSeek"],["交互","动效","组件"],["销售漏斗","线索","转化"],["入职","试用期","转正"],["增值税","进项税","销项税"],["教研","课件","课程大纲"]][i]})),
};
let issues = [];
profile.appChoices[0].learned=[
  {id:"first",from:"请协助",to:"麻烦帮我",active:true,count:4,tone:"口语"},
  {id:"second",from:"检查一下",to:"过一遍",active:false,count:2,tone:"精简"},
  {id:"third",from:"",to:"精修重构图",active:true,count:6},
  {id:"fourth",from:"",to:"交付清单",active:true,count:4},
];
profile.appChoices[0].signals=["按句分段","1 条表达","2 个常说短语"];
profile.appChoices[0].count=6;
const p = await browser.newPage({ viewport: { width: 950, height: 670 } });
p.on("pageerror", (e) => issues.push(e.message));
p.setDefaultTimeout(18000);
await p.addInitScript((data) => {
  window.fixture = ({ action, value }) => {
    if(action==="setup")window.receive({setup:value==="open",page:"听写"});
    if(action==="updateChecks")window.receive({updateChecks:value});
    if(action==="checkUpdate")window.checked=true;
    if(action==="key" && value.written==="fixture-only")window.receive({saved:true});
    if (action === "ready") window.receive(data);
    if(action==="acceptExpression"||action==="forgetExpression"){
      const a=data.appChoices.find(c=>c.id===value.app);
      if(action==="forgetExpression")a.learned=a.learned.filter(x=>x.id!==value.id);
      else {const item=a.learned.find(x=>x.id===value.id);item.active=true;item.accepted=true}
      window.receive({appChoices:data.appChoices});
    }
    if (action === "pref") {
      data.profile[value.field]=value.value;
      window.receive({[value.field]: value.value,profile:data.profile});
    }
    if(action==="appRule"){data.profile.rules[value.app]=value;window.receive({profile:data.profile})}
    if(action==="addSite"){
      const id="web:"+value;
      data.appChoices.push({id,name:value,effective:"自然口吻"});
      data.profile.rules[id]={name:value};
      window.receive({selectApp:id,profile:data.profile,appChoices:data.appChoices})
    }
    if(action==="removeSite"){
      data.appChoices=data.appChoices.filter(x=>x.id!==value);delete data.profile.rules[value];
      window.receive({selectApp:"com.openai.codex",profile:data.profile,appChoices:data.appChoices})
    }
    if(action==="togglePack"){
      const old=data.profile.fields;
      data.profile.fields=old.includes(value)?old.filter(x=>x!==value):[...old,value];
      window.receive({profile:data.profile})
    }
    if(action==="jargon"){data.profile.jargon=value.split("、");window.receive({profile:data.profile})}
    if (action === "page") window.receive({ page: value });
    if(action==="suggest")window.receive({forID:value.id,forText:value.written,suggestions:[{heard:"正州",written:"郑州"},{heard:"陈列管",written:"陈列馆"}]});
    if(action==="edit")window.savedEdit=value;
    if(action==="recheck")window.receive({reviewID:value.id,recheckText:"请把两张精修图发给郑州的陈列馆。",recheckMS:410});
    if(action==="trial")window.receive({trialArmed:true});
    if(action==="cancel")window.receive({trialArmed:false});
  };
}, profile);
try {
  await p.goto(pathToFileURL(resolve(".build/studio.html")).href);
  const shot = async (name) => {
    await p.waitForTimeout(410);
    await p.screenshot({ path: dir + "/" + name + ".png" });
  };
  const tab = async (name) => {
    await p.locator(".primary-nav").getByRole("button",{name,exact:true}).click();
  };
  await shot("home");
  await p.evaluate(()=>window.receive({setup:true,saved:false,mode:"本机听写",connected:false,microphone:false}));
  const press=name=>p.getByRole("button",{name,exact:true}).click();
  await shot("start");
  await press("继续");await shot("listen");
  await p.getByText(/目前仅能试听/).waitFor();
  await press("试听示例");await p.evaluate(()=>window.receive({phase:"failure",demo:true,preview:"部分文字",message:"资源不可用"}));
  await p.getByText("资源不可用",{exact:true}).waitFor();await p.getByText("重试",{exact:true}).waitFor();
  await p.evaluate(()=>window.receive({phase:"idle",demo:false,preview:"",message:""}));
  await press("继续");await shot("setup-key");await press("添加密钥");
  await p.locator('input[type=password]').fill("fixture-only");await press("保存");
  await p.getByRole("combobox",{name:"整理方式"}).waitFor();
  await press("进入听写");
  await p.evaluate(()=>window.receive({mode:"智能整理",connected:true,microphone:true,theme:"浅色"}));
  await tab("设置");await press("关于");await shot("about");
  await press("检查更新");assert.equal(await p.evaluate(()=>window.checked),true);
  await press("重新查看");await shot("start-ready");await press("跳过引导");
  await p.evaluate(()=>window.receive({theme:"深色"}));
  const input=p.getByRole("combobox",{name:"输入麦克风",exact:true});
  await input.click();
  await shot("microphones");
  await p.getByRole("option",{name:"USB audio CODEC",exact:true}).click();
  assert.equal((await input.innerText()).trim(),"USB audio CODEC");
  await p.evaluate(()=>window.receive({micName:"USB audio CODEC",micOptions:[{uid:"bt",name:"蓝牙耳机"}],inputDevice:"未检测到输入设备"}));
  await p.getByText("USB audio CODEC · 已断开",{exact:true}).waitFor();
  await input.click();
  await p.getByRole("option",{name:"跟随系统",exact:true}).click();
  await p.evaluate(()=>window.receive({inputDevice:"蓝牙耳机"}));
  await p.keyboard.press("Control+k");
  await p.getByRole("textbox",{name:"查找功能"}).fill("学习");
  await p.keyboard.press("Enter");
  await p.getByRole("heading",{name:"学习记录",exact:true}).waitFor();
  await tab("文风与行业");
  const choose=async(name,option)=>{
    await p.getByRole("combobox",{name,exact:true}).click();
    await p.getByRole("option",{name:option,exact:true}).click();
  };
  await shot("style");
  await p.getByRole("button",{name:"学习记录",exact:true}).click();
  await p.getByText("精修重构图",{exact:true}).waitFor();
  await shot("habits");
  await p.getByRole("textbox",{name:"搜索短语"}).fill("交付");
  assert.equal(await p.locator(".memory-row:not(.captions)").count(),1);
  await p.getByRole("textbox",{name:"搜索短语"}).fill("");
  await p.getByRole("button",{name:"常说短语",exact:true}).click();
  assert.equal(await p.locator(".memory-row:not(.captions)").count(),2);
  await p.getByRole("button",{name:"全部",exact:true}).click();
  await p.getByRole("button",{name:"采用",exact:true}).click();
  await p.getByText(/手动采用/).waitFor();
  const chosen=p.locator(".memory-row").filter({hasText:"过一遍"});
  await chosen.getByText("忘记",{exact:true}).click();
  await chosen.getByText("确认忘记",{exact:true}).click();
  await chosen.waitFor({state:"detached"});
  await choose("查看应用","信息");
  await p.getByText(/还没有学习记录/).waitFor();
  await choose("查看应用","Codex");
  await tab("文风与行业");
  await p.getByRole("button",{name:"行业词",exact:true}).click();
  const mixed=p.getByRole("switch",{name:"中英文混说"});
  await mixed.click();
  assert.equal(await mixed.getAttribute("aria-checked"),"false");
  await mixed.click();
  await p.getByRole("button",{name:/短视频直播/}).click();
  await p.getByRole("textbox",{name:"我的专有词"}).fill("光影工作室、平面设计部");
  await p.getByRole("button",{name:"保存词表"}).click();
  await shot("fields");
  await p.getByRole("button",{name:"按应用",exact:true}).click();
  await choose("优先领域","软件开发");
  await shot("app");
  await p.getByRole("switch",{name:"此应用仅用本机"}).click();
  await p.getByText("仅在本机处理",{exact:true}).waitFor();
  await choose("选择应用","信息");
  await p.getByText("聊天短句 · 示例").waitFor();
  await p.getByRole("button",{name:"添加网站"}).click();
  const host=p.getByRole("textbox",{name:"网站域名"});
  await host.fill("https://github.com/private");
  const add=p.getByRole("button",{name:"添加",exact:true});
  assert.equal(await add.isDisabled(),true);
  await host.fill("github.com");
  await shot("website");
  await add.click();
  await p.getByText("此网站仅用本机",{exact:true}).waitFor();
  await p.getByRole("button",{name:"移除",exact:true}).click();
  await p.getByRole("button",{name:"确认移除",exact:true}).click();
  await p.getByText("仅在本机处理",{exact:true}).waitFor();
  assert.equal(await p.getByText("此网站仅用本机",{exact:true}).count(),0);
  await p.getByRole("button",{name:"长段听写",exact:true}).click();
  await choose("单次时长","25 分钟");
  await shot("length");
  await tab("听写");
  await p.getByRole("button",{name:"试写到光标"}).click();
  await p.getByRole("button",{name:"取消试写"}).waitFor();
  await shot("armed");
  await p.keyboard.press("Escape");
  await p.getByRole("button",{name:"试写到光标"}).waitFor();
  await p.evaluate(()=>window.receive({connected:false,theme:"浅色"}));
  await p.getByRole("button",{name:"开启辅助功能"}).waitFor();
  assert.equal(await p.getByRole("button",{name:"试写到光标"}).count(),0);
  await shot("access");
  await p.evaluate(()=>window.receive({connected:true,theme:"深色",conflict:true,actions:{"粘贴上一条":"⌃⌥⌘V","语音翻译":"⌃⌥T","语音提问":"⌃⌥J"}}));
  await p.getByRole("button",{name:"自定义快捷键",exact:true}).click();
  await p.getByRole("button",{name:"设置语音翻译快捷键"}).waitFor();
  await tab("听写");
  await tab("我的声纹");
  await shot("voice");
  await p.getByRole("button",{name:"开始试说"}).waitFor();
  await p.evaluate(()=>window.receive({checkingVoice:true,enrolling:true,progress:0.38}));
  await p.getByText("正在试说 · 请自然朗读").waitFor();
  await shot("voice-check");
  await p.evaluate(()=>window.receive({checkingVoice:false,enrolling:false,progress:0}));
  await p.getByRole("button", { name: /严格/ }).click();
  assert.equal(
    await p.getByRole("button", { name: /严格/ }).getAttribute("aria-pressed"),
    "true",
  );
  await p.getByText("删除声纹", { exact: true }).click();
  await shot("dialog");
  await p.keyboard.press("Escape");
  await tab("设置");
  await shot("settings");
  await p.getByRole("button", {name:"快捷操作",exact:true}).click();
  await shot("actions");
  await p.getByRole("combobox",{name:"翻译为"}).click();
  await p.getByRole("option",{name:"简体中文"}).click();
  await p.getByRole("combobox",{name:"翻译为"}).filter({hasText:"简体中文"}).waitFor();
  await p.getByRole("button",{name:"输入",exact:true}).click();
  await p.getByRole("combobox", { name: "语言" }).click();
  await shot("select");
  await p.keyboard.press("ArrowDown");
  await p.keyboard.press("Enter");
  await p.getByText("浅色", { exact: true }).click();
  await shot("light");
  await p.getByText("文字处理", { exact: true }).click();
  await p.getByRole("combobox", { name: "整理方式" }).click();
  await p.keyboard.press("Escape");
  await p.setViewportSize({ width: 840, height: 595 });
  for (const page of [
    "快捷短语",
    "学习记录",
    "个人词典",
    "最近记录",
    "听写",
    "我的声纹",
    "设置",
  ]) {
    await tab(page);
    await p.waitForTimeout(300);
    if (
      await p.evaluate(
        () =>
          document.querySelector("main").scrollWidth >
          document.querySelector("main").clientWidth + 1,
      )
    )
      issues.push("overflow " + page);
  }
  await tab("听写");
  await p.evaluate(()=>window.receive({inputDevice:"未检测到输入设备"}));
  await p.getByRole("button",{name:"检查声音输入"}).waitFor();
  await p.evaluate(()=>window.receive({inputDevice:"系统默认麦克风",autoLearn:true,protected:true,vocabulary:["摄影师","DeepSeek"],learnedWords:["郑州"],learnedIDs:["term1"],terms:[{id:"term1",heard:"正州",written:"郑州"}]}));
  await tab("个人词典");
  await p.getByText("撤销学习").waitFor();
  await p.getByRole("button",{name:"导入词库"}).click();
  await p.getByRole("button",{name:"确认导入"}).waitFor();
  await p.keyboard.press("Escape");
  await p.evaluate(()=>window.receive({importedCount:2,importedRules:1,terms:[{id:"term1",heard:"正州",written:"郑州"},{id:"term2",heard:"陈列管",written:"陈列馆",origin:"noType"},{id:"term3",heard:"",written:"云河",origin:"noType"}]}));
  await p.getByText("识别提示",{exact:true}).waitFor();
  await shot("auto");
  await p.getByRole("button",{name:"撤销导入"}).click();
  await p.getByRole("button",{name:"确认撤销"}).waitFor();
  await p.keyboard.press("Escape");
  await p.evaluate(()=>window.receive({page:"听写",platform:"win",theme:"浅色",key:"Ctrl",lang:"auto",actions:{}}));
  await shot("win-home");
  await p.evaluate(()=>window.receive({setup:true,ready:false,preparing:true,modelPercent:37}));
  await p.getByRole("progressbar",{name:"模型下载进度"}).waitFor();
  await shot("win-model");
  await p.evaluate(()=>window.receive({preparing:false,modelError:"离线模型下载失败"}));
  await p.getByRole("button",{name:"重试",exact:true}).waitFor();
  await p.evaluate(()=>window.receive({ready:true,modelError:"",setup:false,protected:false,liveCaption:true}));
  await tab("设置");await press("输入");
  assert.equal(await p.getByRole("switch",{name:"实时字幕"}).getAttribute("aria-checked"),"true");
  await p.evaluate(()=>window.receive({protected:true}));
  await p.locator('button[aria-label="实时字幕"][disabled]').waitFor();
  assert.equal(await p.getByRole("switch",{name:"实时字幕"}).isDisabled(),true);
  await tab("文风与行业");await press("按应用");await press("添加网站");
  await p.getByRole("textbox",{name:"网站域名"}).fill("docs.example.net");
  await press("添加");await p.getByText("此网站仅用本机",{exact:true}).first().waitFor();
  await shot("win-domain");
  assert.equal(await p.locator(".primary-nav").getByText("学习记录").count(),1);
  await tab("学习记录");await p.getByRole("heading",{name:"学习记录",exact:true}).waitFor();
  await tab("设置");await press("关于");await press("检查更新");
  await p.evaluate(()=>window.receive({nextVersion:"1.11.2",updateMessage:"发现新版本 1.11.2"}));
  await press("下载并安装");await p.getByRole("button",{name:"下载并重启"}).waitFor();await p.keyboard.press("Escape");
  await p.evaluate(()=>window.receive({platform:"mac",lang:"zh_CN",key:"·"}));
  await p.evaluate(()=>window.receive({page:"最近记录",theme:"浅色",entries:[{id:"long",date:Date.now(),text:"开会前先发一份选片给设计师。".repeat(11),app:"测试文稿",source:"保留原文",receipt:"已输入",verified:true,reason:"请求超时",ms:4010,cloudMS:4000}]}));
  await p.getByText("声纹通过").waitFor();
  assert.ok(await p.locator(".journal .line-text").evaluate(e=>e.scrollHeight<=e.clientHeight+1));
  await shot("long-history");
  await p.evaluate(()=>window.receive({page:"最近记录",theme:"浅色",entries:[{id:"fixture",date:Date.now(),source:"智能整理",raw:"请把两张金修图发给正州的陈列管",local:"请把两张精修图发给正州的陈列管",candidate:"请把两张精修图发给正州的陈列管。",text:"请把两张精修图发给正州的陈列管。",ms:947,cloudMS:718,timing:{asr:100,first:98,capture:5086,speaker:84,gate:3,kept:2,skipped:1,overlap:650,write:114},reason:"已采用",receipt:"已输入"}]}));
  await p.locator("article .line-open").first().click();
  await p.getByText("识别原文",{exact:true}).waitFor();
  await p.getByText("DeepSeek 校对",{exact:true}).waitFor();
  await p.getByText("分段耗时",{exact:true}).click();
  await p.getByText("停止后筛选",{exact:true}).waitFor();
  await p.getByText("已跳过不匹配或不确定的声音",{exact:false}).first().waitFor();
  await shot("trace");
  await p.getByText("分段耗时",{exact:true}).click();
  await p.getByRole("button",{name:"用 DeepSeek 重新校对"}).click();
  await p.getByText("重新校对 · 410 毫秒").waitFor();
  assert.ok((await p.locator("textarea").inputValue()).includes("正州"));
  await p.getByRole("button",{name:"采用此版"}).last().click();
  await p.locator(".learn-words button").first().click();
  await p.evaluate(()=>window.receive({theme:"深色"}));
  await p.getByRole("button",{name:"记住并复制"}).scrollIntoViewIfNeeded();
  await shot("learn");
  assert.equal(await p.locator(".learn-words [aria-pressed=true]").count(),1);
  await p.getByRole("button",{name:"记住并复制"}).click();
  assert.equal(await p.evaluate(()=>window.savedEdit.learnPairs[0].written),"郑州");
  assert.equal(await p.evaluate(()=>window.savedEdit.learnPairs.length),1);
  assert.equal(await p.locator("select:visible").count(), 0);
  console.log(issues);
  assert.equal(issues.length, 0);
} finally {
  await browser.close();
}
