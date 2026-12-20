const url=import.meta.env.VITE_SUPABASE_URL;
const key=import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
export async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{
 if(!url||!key) throw new Error("Configurá las variables públicas de Supabase.");
 const response=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:key,"Content-Type":"application/json"},body:JSON.stringify(args)});
 if(!response.ok) throw new Error("Error de consulta ("+response.status+")");
 return response.json() as Promise<T>;
}