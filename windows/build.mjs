import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync,existsSync,mkdirSync,copyFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'
process.chdir(fileURLToPath(new URL('..',import.meta.url)))
const run=(exe,args)=>execFileSync(exe,args,{stdio:'inherit'})
const cache='.build/windows', dest=resolve('.build/portable')
mkdirSync(cache,{recursive:true})
function verify(file,sha){
 if(createHash('sha256').update(readFileSync(file)).digest('hex')!==sha)throw Error('checksum '+file)
}
function download(file,url,sha){
 if(!existsSync(file))run('curl',['-fsSL','--retry','2','--proto','=https','--proto-redir','=https',url,'-o',file])
 verify(file,sha)
}
if(!existsSync('ui/node_modules'))run(process.platform==='win32'?'cmd.exe':'npm',process.platform==='win32'?['/c','npm ci --prefix ui --no-audit --no-fund']:['ci','--prefix','ui','--no-audit','--no-fund'])
run(process.execPath,['ui/build.mjs'])
const base='https://github.com/k2-fsa/sherpa-onnx/releases/download/'
const name='sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17'
download(cache+'/standard.tar.bz2',base+'asr-models/'+name+'.tar.bz2','7d1efa2138a65b0b488df37f8b89e3d91a60676e416f515b952358d83dfd347e')
run('tar',['-xf',cache+'/standard.tar.bz2','-C',cache,name+'/model.int8.onnx',name+'/tokens.txt',name+'/LICENSE'])
mkdirSync('.build/deps',{recursive:true})
download('.build/deps/voice.onnx',base+'speaker-recongition-models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx','53cab20ba8f2eb2f6e2d89ecc18e88ef3222169b61b4419cbc13666744a4574b')
if(!existsSync('.build/sample.wav')){
 if(process.platform==='darwin'){
 run('say',['-v','Tingting','-r','205','-o','.build/sample.aiff','今天下午三点，把新版发给我。'])
 run('afconvert',['-f','WAVE','-d','LEI16@16000','-c','1','.build/sample.aiff','.build/sample.wav'])
 }else if(process.platform==='win32'){
 run('powershell.exe',['-NoProfile','-Command',"$ErrorActionPreference='Stop'; Add-Type -AssemblyName System.Speech; $v=New-Object System.Speech.Synthesis.SpeechSynthesizer; $v.SelectVoiceByHints('NotSet','NotSet',0,[cultureinfo]'zh-CN');$format=[System.Speech.AudioFormat.SpeechAudioFormatInfo]::new(16000,'Sixteen','Mono');$v.SetOutputToWaveFile([IO.Path]::GetFullPath('.build/sample.wav'),$format);$v.Speak('今天下午三点，把新版发给我。'); $v.Dispose()"])
 }else throw Error('Place a mono 16 kHz 16-bit speech sample in .build/sample.wav before building.')
}
const turns='sherpa-onnx-pyannote-segmentation-3-0'
download('.build/deps/turns.tar.bz2',base+'speaker-segmentation-models/'+turns+'.tar.bz2','24615ee884c897d9d2ba09bb4d30da6bb1b15e685065962db5b02e76e4996488')
run('tar',['-xf','.build/deps/turns.tar.bz2','-C',cache,turns+'/model.onnx',turns+'/LICENSE'])
verify(cache+'/'+turns+'/model.onnx','220ad67ca923bef2fa91f2390c786097bf305bceb5e261d4af67b38e938e1079')
copyFileSync('windows/voice.ico','.build/voice.ico')
run('dotnet',['restore','windows','--locked-mode'])
run('dotnet',['publish','windows','--no-restore','-c','Release','-o',dest])
mkdirSync(dest+'/models',{recursive:true})
for(const file of ['tokens.txt','model.int8.onnx','LICENSE'])copyFileSync(cache+'/'+name+'/'+file,dest+'/models/'+file)
copyFileSync(cache+'/'+turns+'/model.onnx',dest+'/models/turns.onnx')
copyFileSync(cache+'/'+turns+'/LICENSE',dest+'/models/Segmentation-LICENSE.txt')
copyFileSync('.build/deps/voice.onnx',dest+'/models/voice.onnx')
for(const f of ['README.md','PRIVACY.md','LICENSE','THIRD_PARTY.md'])copyFileSync(f,dest+'/'+f)
writeFileSync(dest+'/先读我.txt','\uFEFF'+readFileSync('windows/pilot.txt','utf8').replace(/\r?\n/g,'\r\n'))
