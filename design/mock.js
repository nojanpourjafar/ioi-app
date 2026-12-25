// <div class="day" data-m="18:40 a h,21:14"> : marks on a 04:00-04:00 line
document.querySelectorAll('.day[data-m]').forEach(el=>{
  (el.dataset.m?el.dataset.m.split(','):[]).forEach(s=>{
    const [t,...f]=s.trim().split(' '),[h,m]=t.split(':').map(Number),i=document.createElement('i');
    i.style.left=(((h+m/60+20)%24)/24*100)+'%';i.className=f.join(' ');el.append(i);
  });
  if(el.dataset.axis!==undefined)el.insertAdjacentHTML('beforeend','<span style="left:0">04</span><span style="left:47%">16</span><span style="right:0">04</span>');
});
