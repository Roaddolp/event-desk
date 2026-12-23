export function paymentStatus(submitted:boolean,paid:boolean,hasRecord:boolean){return paid?'Paid':submitted?'Awaiting payment':hasRecord?'Not marked paid':'Not submitted';}
