export function CircularProgress({value,label}:{value:number;label:string}){
 const n=Math.min(40,Math.max(0,value)),percent=Math.round(n/40*100),radius=48,circumference=2*Math.PI*radius;
 return <div className="production-circle"><div className="production-ring" role="progressbar" aria-label={label} aria-valuemin={0} aria-valuemax={40} aria-valuenow={n} aria-valuetext={`${n} of 40, ${percent}%`}><svg viewBox="0 0 112 112" aria-hidden="true"><circle className="ring-track" cx="56" cy="56" r={radius}/><circle className="ring-value" cx="56" cy="56" r={radius} strokeDasharray={circumference} strokeDashoffset={circumference*(1-n/40)}/></svg><strong aria-hidden="true">{percent}%</strong></div><div><h3>{label}</h3><p>{n}<span> / 40 events</span></p></div></div>;
}
