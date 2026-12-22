import {X509Certificate} from 'node:crypto';

export function databaseTLS(value){
 const ca=(value??'').trim();
 if(!ca)throw Object.assign(new Error('Database CA certificate required'),{code:'DATABASE_CA_REQUIRED'});
 try{
  if(!ca.startsWith('-----BEGIN CERTIFICATE-----')||!ca.endsWith('-----END CERTIFICATE-----'))throw Error();
  new X509Certificate(ca);
 }catch{throw Object.assign(new Error('Invalid database CA certificate'),{code:'DATABASE_CA_INVALID'});}
 return {ca,rejectUnauthorized:true};
}
