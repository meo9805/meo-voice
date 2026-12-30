// Sign the ZIP built from the same MeoVoice.exe. Accept a PKCS#8 P-256
// credential only in the release process. Only the public key ships.
import {createHash,createPrivateKey,sign,verify} from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import {fileURLToPath} from "node:url";
const folder=path.dirname(fileURLToPath(import.meta.url));
const version=fs.readFileSync(path.join(folder,"MeoVoice.csproj"),"utf8").match(/<Version>(\d+\.\d+\.\d+)<\/Version>/)[1]+".0";
const pub=fs.readFileSync(path.join(folder,"Updates.cs"),"utf8").match(/string Public = "([^"]+)"/)[1];
const [zip,exe,output]=process.argv.slice(2);
if(path.basename(zip)!=="MeoVoice-"+version+".zip")throw Error("Unexpected version");
const secret=process.env.RELEASE_SIGNING_KEY;
delete process.env.RELEASE_SIGNING_KEY;
if(!secret)throw Error("Missing release credential");
const hash=file=>createHash("sha256").update(fs.readFileSync(file)).digest("hex").toUpperCase();
const manifest={Version:version,Product:"meo-voice-windows-x64",Sha256:hash(zip),Bytes:fs.statSync(zip).size,ExeSha256:hash(exe)};
const data=Buffer.from(JSON.stringify(manifest));
const sig=sign("sha256",data,{key:createPrivateKey({key:Buffer.from(secret,"base64"),format:"der",type:"pkcs8"}),dsaEncoding:"ieee-p1363"});
if(!verify("sha256",data,{key:Buffer.from(pub,"base64"),format:"der",type:"spki",dsaEncoding:"ieee-p1363"},sig))throw Error("Wrong release credential");
fs.mkdirSync(output,{recursive:true});
fs.writeFileSync(path.join(output,"latest.json"),JSON.stringify({data:data.toString("base64"),signature:sig.toString("base64")}));
fs.writeFileSync(path.join(output,path.basename(zip)+".sha256"),manifest.Sha256+"  "+path.basename(zip)+"\n");
console.log("Signed",version,manifest.Bytes);
