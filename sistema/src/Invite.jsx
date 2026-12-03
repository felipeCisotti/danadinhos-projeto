import React,{useEffect,useState} from 'react';
import {supabase} from './supabase';
import {dateLabel} from './domain';

export default function Invite(){
  const token=location.hash.slice(1);
  const [party,setParty]=useState(null),[stage,setStage]=useState('loading'),[error,setError]=useState('');
  useEffect(()=>{
    let active=true;
    async function load(){
      if(!/^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i.test(token)){setStage('invalid');return;}
      try{
        const {data,error}=await supabase.rpc('read_party_invite',{p_token:token});
        if(!active)return;
        if(error)throw error;
        if(data?.[0]){setParty(data[0]);setStage('form');}else setStage('invalid');
      }catch{if(active)setStage('offline');}
    }
    load();return()=>{active=false};
  },[token]);
  async function confirm(e){
    e.preventDefault();if(stage!=='form')return;
    const f=new FormData(e.currentTarget);
    setStage('saving');setError('');
    try{
      const {error}=await supabase.rpc('confirm_party_invite',{p_token:token,p_name:f.get('name').trim(),p_phone:f.get('phone').trim(),p_age:Number(f.get('age'))});
      if(error){if(error.message.includes('indisponível')){setStage('invalid');return;}throw error;}
      setStage('done');
    }catch{setError('Não foi possível confirmar. Confira os dados e tente novamente.');setStage('form');}
  }
  return <main className="login-page"><section className="access"><div className="card"><h1>🎉 Convite Danadinhos</h1>
    {stage==='loading'?<p role="status">Abrindo convite…</p>:stage==='invalid'?<p>Este convite não está disponível. Verifique o link com quem organizou a festa.</p>:stage==='offline'?<p>Não foi possível abrir o convite. <button onClick={()=>location.reload()}>Tentar novamente</button></p>:<>
    <p style={{marginTop:20}}>Esperamos você em <strong>{dateLabel(party.event_date)} às {party.event_time.slice(0,5)}</strong> no Buffet Danadinhos, Rua Ananias de Carvalho, 558, Monte Alto – SP.</p>
    {stage==='done'?<div role="status"><h2>Presença confirmada!</h2><p>Seu nome está na lista da recepção.</p><button className="primary" onClick={()=>setStage('form')}>Confirmar outra pessoa</button></div>:<form onSubmit={confirm}>
    <label>Nome da pessoa ou criança<input name="name" required maxLength={200} autoComplete="name"/></label>
    <label>Idade em anos<input name="age" type="number" min="0" max="120" step="1" required/></label>
    <label>Telefone de contato ou do responsável<input name="phone" type="tel" autoComplete="tel" required maxLength={40} placeholder="(16) 99999-9999"/></label>
    {error&&<p role="alert" className="alert">{error}</p>}<button className="primary" disabled={stage==='saving'}>{stage==='saving'?'Confirmando…':'CONFIRMAR PRESENÇA'}</button></form>}</>}
  </div></section></main>;
}
