#pragma once
#include "../.build/deps/c-api.h"
#include "../.build/deps/onnxruntime_c_api.h"
#include <stdlib.h>
#include <string.h>

// One session per process, owned by the serial speaker actor.
typedef struct MeoTurns {
  const OrtApi *api;
  OrtEnv *env;
  OrtSession *session;
  OrtMemoryInfo *memory;
} MeoTurns;

static inline void meoCloseTurns(MeoTurns *t) {
  if(!t) return;
  if(t->session) t->api->ReleaseSession(t->session);
  if(t->memory) t->api->ReleaseMemoryInfo(t->memory);
  if(t->env) t->api->ReleaseEnv(t->env);
  free(t);
}
#define MEO_CHECK(expr) do { OrtStatus *e=(expr); if(e){api->ReleaseStatus(e);goto fail;} } while(0)

static inline MeoTurns *meoOpenTurns(const char *path) {
  const OrtApi *api=OrtGetApiBase()->GetApi(ORT_API_VERSION);
  if(!api) return NULL;
  MeoTurns *t=(MeoTurns *)calloc(1,sizeof(MeoTurns));
  if(!t) return NULL;
  t->api=api;
  OrtSessionOptions *opts=NULL;
  MEO_CHECK(api->CreateEnv(ORT_LOGGING_LEVEL_ERROR,"meo",&t->env));
  MEO_CHECK(api->CreateSessionOptions(&opts));
  MEO_CHECK(api->SetIntraOpNumThreads(opts,2));
  MEO_CHECK(api->AddSessionConfigEntry(opts,"session.intra_op.allow_spinning","0"));
  MEO_CHECK(api->CreateCpuMemoryInfo(OrtArenaAllocator,OrtMemTypeDefault,&t->memory));
  MEO_CHECK(api->CreateSession(t->env,path,opts,&t->session));
  api->ReleaseSessionOptions(opts);
  return t;
fail:
  if(opts) api->ReleaseSessionOptions(opts);
  meoCloseTurns(t);
  return NULL;
}

// Output is the model's seven log probabilities per frame.
static inline int meoSegment(MeoTurns *t,const float *pcm,int n,float *out,int capacity) {
  if(!t || !pcm || !out || n<16000 || n>160000) return -1;
  const OrtApi *api=t->api;
  OrtValue *x=NULL,*y=NULL;
  OrtTensorTypeAndShapeInfo *info=NULL;
  int64_t dims[3]={1,1,n};
  const char *input="x",*output="y";
  const OrtValue *inputs[1];
  void *ptr=NULL;
  size_t total=0;
  int frames=-1;
  ONNXTensorElementDataType type;
  MEO_CHECK(api->CreateTensorWithDataAsOrtValue(t->memory,(void*)pcm,sizeof(float)*n,dims,3,ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,&x));
  inputs[0]=x;
  MEO_CHECK(api->Run(t->session,NULL,&input,inputs,1,&output,1,&y));
  MEO_CHECK(api->GetTensorTypeAndShape(y,&info));
  MEO_CHECK(api->GetTensorShapeElementCount(info,&total));
  MEO_CHECK(api->GetTensorElementType(info,&type));
  if(type!=ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT || !total || total>capacity || total%7) goto fail;
  MEO_CHECK(api->GetTensorMutableData(y,&ptr));
  memcpy(out,ptr,total*sizeof(float));
  frames=(int)(total/7);
fail:
  if(info) api->ReleaseTensorTypeAndShapeInfo(info);
  if(x) api->ReleaseValue(x);
  if(y) api->ReleaseValue(y);
  return frames;
}
#undef MEO_CHECK
