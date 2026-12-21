const url=import.meta.env.VITE_SUPABASE_URL;
const key=import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;

// All current RPCs are read-only. Retry one transient timeout, never report it as no data.
export async function rpc<T>(name:string,args:Record<string,unknown>={},signal?:AbortSignal):Promise<T>{
 if(!url||!key) throw new Error("Configurá las variables públicas de Supabase.");
 for(let attempt=0;attempt<2;attempt++){
  const response=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:key,"Content-Type":"application/json"},body:JSON.stringify(args),signal});
  if(response.ok)return response.json() as Promise<T>;
  const detail=await response.json().catch(()=>null);
  const transient=detail?.code==='57014'||[502,503,504].includes(response.status);
  if(transient&&attempt===0&&!signal?.aborted){
   await new Promise<void>(resolve=>setTimeout(resolve,350));
   if(signal?.aborted)throw new DOMException('Solicitud cancelada','AbortError');
   continue;
  }
  throw new Error(transient?'La consulta demoró demasiado. Probá nuevamente.':'No se pudo completar la consulta.');
 }
 throw new Error('No se pudo completar la consulta.');
}
