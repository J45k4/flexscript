// Device-free validation of the actual WebGPU upload packets, including
// the escape links the shader follows, and edits applied across frames.
import assert from "node:assert/strict"

export function checkWebTrees(a) {
    // Taking a still can add the default studio probe while the engine is
    // laying out its very first asset table. No preview buffers exist yet.
    const cold = a.engine_create(80n,50n,1n,0n)
    assert(cold && a.engine_browser_attach(cold,4n,1n) && a.engine_browser_tracer(cold,134217728n))
    assert(a.engine_add(cold,0n,a.engine_box(cold,900n,900n,900n),
        a.engine_surface(cold,0x806344n,255n,0n,0n,900n)))
    assert.equal(a.engine_photo_samples(cold),64n)
    const film = a.engine_browser_ray_photo(cold,8n,0n,0n,0n,173n,99n)
    assert(film)
    assert.equal(a.engine_stat(cold,23n),1048584n)
    for (let i=0n; i<8n; i++) {
        assert(a.engine_browser_ray_step(cold,i))
        const sensor = new DataView(a.memory.buffer,Number(film)+704+208,8)
        assert.equal(sensor.getUint32(0,true),173)
        assert.equal(sensor.getUint32(4,true),99)
        assert.equal(a.engine_width(cold),80n)
        assert.equal(a.engine_height(cold),50n)
        assert(a.engine_browser_uploaded(film))
    }
    assert(a.engine_browser_ray_exposed(cold,1000n,100n))
    assert.equal(a.engine_preview_method(cold),0n)
    assert.equal(a.engine_photo_method(cold),2n)
    assert.equal(a.engine_stat(cold,32n),12n)
    assert.equal(a.engine_stat(cold,20n),80n+9n*256n+32n+4n)
    assert(a.engine_browser_plan(cold))
    assert.equal(a.engine_stat(cold,23n),1048584n)
    const resident=a.engine_stat(cold,20n)
    assert(a.engine_limits(cold,500n,0n,resident+80n*50n*4n+512n,60n))
    assert.equal(a.engine_browser_ray_photo(cold,8n,0n,0n,0n,80n,50n),0n)
    assert.equal(a.engine_photo_reason(cold),4n)
    assert.equal(a.engine_stat(cold,20n),resident)
    assert.equal(a.engine_stat(cold,23n),1048584n)
    a.engine_close(cold)

    // The first presented view may already be moving. The canvas must
    // not inherit a provisional raster size before the tracer starts.
    const movingStart=a.engine_create(960n,600n,1n,0n)
    assert(movingStart && a.engine_browser_attach(movingStart,4n,1n) &&
           a.engine_browser_tracer(movingStart,134217728n))
    assert(a.engine_add(movingStart,0n,a.engine_box(movingStart,700n,600n,500n),a.engine_material(movingStart,0x806344n)))
    assert(a.engine_interacting(movingStart,1n) && a.engine_fit(movingStart,960n,600n))
    assert(a.engine_browser_plan(movingStart) && a.engine_browser_rays(movingStart))
    assert(a.engine_browser_uploaded(a.engine_browser_rays(movingStart)))
    assert(a.engine_presented(movingStart,500n,100n,0n,0n,0n))
    assert.equal(a.engine_width(movingStart),960n)
    assert.equal(a.engine_height(movingStart),600n)
    assert(a.engine_stat(movingStart,35n)>0n && a.engine_stat(movingStart,35n)<960n)
    a.engine_close(movingStart)

    const e = a.engine_create(360n,225n,64n,0n)
    assert(e && a.engine_browser_attach(e,4n,1n) && a.engine_browser_tracer(e,134217728n))
    const material = a.engine_material(e,0x806344n)
    const vertexBuffer = mesh => new DataView(a.memory.buffer).getBigUint64(Number(a.en_mesh(e,mesh)),true)
    const narrow = a.engine_box(e,490n,375n,420n)
    const box = a.engine_dynamic_mesh(e,vertexBuffer(narrow),36n)
    const sphere = a.engine_sphere(e,300n,24n)
    assert(a.engine_lod(e,sphere,0n,0n))
    const group = a.engine_group(e,0n)
    const ids = new Set()
    for (let i=0n; i<32n; ++i) {
        const id = a.engine_add(e, group, i%2n ? box : sphere, material)
        assert(id && a.engine_position(e,id,(i%8n-4n)*556n,(i/8n-2n)*485n,i*5n))
        assert(a.engine_rotation(e,id,370n*i,-2100n*i,27n*i) && a.engine_scale(e,id,500n+i*23n))
        ids.add(Number(id))
    }
    const stat = i => Number(a.engine_stat(e,BigInt(i)))
    const buffers = []
    function plan() {
        assert(a.engine_browser_plan(e))
        const c = a.engine_browser_rays(e)
        if (c) {
            const mem = new DataView(a.memory.buffer)
            const read = addr => mem.getUint32(addr,true)
            const p = i => read(Number(c)+i)
            let bytes = 544
            for (let op=p(0), end=op+p(8)*32; op<end; op+=32) {
                const b=read(op), at=read(op+8), src=read(op+16), len=read(op+24)
                assert(b>0 && b<=4 && len && !((len|at)&3) && at+len<=p(8+b*8))
                if (!buffers[b] || buffers[b].byteLength!==p(8+b*8))
                    buffers[b]=new ArrayBuffer(p(8+b*8))
                new Uint8Array(buffers[b],at,len).set(new Uint8Array(mem.buffer,src,len))
                bytes+=len
            }
            assert.equal(stat(10),p(104) ? bytes : 0)
            a.engine_browser_uploaded(c)
        }
        assert(a.engine_presented(e,500n,100n,0n,0n,0n))
        return c
    }
    function checkTrees() {
        const f = buffers.map(b => new Float32Array(b))
        const u = buffers.map(b => new Uint32Array(b))
        const seen = new Set(), meshes = new Map()
        function tree(which, start, leaf) {
            const index=start*8
            const item=u[which][index+3], end=u[which][index+7]
            assert(end>start && end*8<=u[which].length)
            const lo=f[which].slice(index,index+3), hi=f[which].slice(index+4,index+7)
            const contains = v => {
                for (let i=0; i<3; ++i) assert(lo[i]<=v[i] && v[i]<=hi[i], "BVH encloses its primitive")
            }
            if (item) {
                assert.equal(end,start+1)
                leaf(item,contains)
            } else {
                const left=tree(which,start+1,leaf), right=tree(which,left.end,leaf)
                assert.equal(right.end,end)
                for (const child of [left,right]) { contains(child.lo); contains(child.hi) }
            }
            return {end,lo,hi}
        }
        const scene=tree(3,0,(id,contains) => {
            assert(ids.has(id) && !seen.has(id))
            seen.add(id)
            const base=id*32, root=u[4][base+12], origin=u[4][base+16]
            if (!meshes.has(root)) {
                const faces = new Set()
                tree(2,root,(packed,inside) => {
                    const addr=packed>>>3, n=packed&7
                    assert(n>=1 && n<=4)
                    for (let i=0; i<n; ++i) {
                        const v=u[1][addr+i]
                        assert(!faces.has(v) && v>=origin && (v-origin)%24===0)
                        faces.add(v)
                        for (let j=0; j<24; j+=8) inside(f[1].subarray(v+j,v+j+3))
                    }
                })
                const mesh = id%2===0 ? sphere : box
                const count=Number(new DataView(a.memory.buffer).getBigUint64(Number(a.en_mesh(e,mesh))+16,true))/3
                assert.equal(faces.size,count)
                assert.equal(Math.max(...faces),origin+(count-1)*24)
                meshes.set(root,faces)
            }
            const m=f[4].subarray(base,base+12)
            for (const v of meshes.get(root)) {
                for (let j=0; j<24; j+=8) {
                    const p=f[1].subarray(v+j,v+j+3)
                    contains([0,4,8].map(i=>m[i]*p[0]+m[i+1]*p[1]+m[i+2]*p[2]+m[i+3]))
                }
            }
        })
        assert.equal(scene.end,2*ids.size-1)
        assert.equal(meshes.size,2)
        assert.deepEqual(seen,ids)
    }
    assert(plan())
    assert.equal(stat(33),3)
    checkTrees()
    // All sixteen instances retain their matrices. Only their shared
    // vertices and the two levels of bounds need to change.
    const wide = a.engine_box(e,1520n,529n,421n)
    const geometry = () => new Uint8Array(buffers[1]).slice()
    const original = geometry()
    assert(a.engine_update_mesh(e,box,vertexBuffer(wide),36n))
    const capture = a.engine_browser_ray_photo(e,8n,0n,0n,0n,80n,50n)
    assert(capture && !new DataView(a.memory.buffer).getUint32(Number(capture)+120,true),
        "a still taken before the next preview cannot share stale geometry")
    a.engine_shutter_cancel(e)
    assert(plan())
    assert.equal(stat(33),2)
    assert(stat(17)>36*32 && stat(17)<36*32+24*32 && !stat(23))
    assert.notDeepEqual(geometry(),original)
    checkTrees()
    assert(a.engine_update_mesh(e,box,vertexBuffer(wide),36n) && plan())
    assert(!stat(33) && !stat(17) && !stat(16))
    assert(a.engine_update_mesh(e,box,vertexBuffer(narrow),36n) && plan())
    assert.equal(stat(33),2)
    assert.deepEqual(geometry(),original)
    checkTrees()
    assert(a.engine_position(e,8n,300n,-90n,120n))
    assert(plan())
    assert.equal(stat(33),1)
    assert.equal(stat(0),1)
    assert(!stat(17) && !stat(23))
    checkTrees()
    assert(a.engine_flags(e,12n,1n))
    ids.delete(12)
    plan()
    checkTrees()
    assert(a.engine_rotation(e,group,13000n,35000n,0n))
    plan()
    checkTrees()
    assert(a.engine_tint(e,8n,0x123456n))
    plan()
    assert.equal(stat(16),64)
    assert(!stat(33) && !stat(17))
    assert.equal(a.engine_preview_samples(e),1n)
    // The alpha byte travels with the instance tint. Mode -1 multiplies
    // it by texture coverage without changing mesh or scene bounds.
    const surface = () => new Uint32Array(buffers[4],8*128+64,8)
    const blended = () => new DataView(a.memory.buffer).getUint32(Number(a.engine_browser_rays(e))+568,true)
    assert.equal(surface()[1],0xff123456)
    assert.equal(blended(),0)
    const data=a.engine_buffer(4n)
    new DataView(a.memory.buffer).setUint32(Number(data),0x80ffffff,true)
    const map=a.engine_texture(e,data,1n,1n)
    a.engine_buffer_free(data,4n)
    const pane=a.engine_surface(e,0x8acfdcn,42n,map,75n,280n)
    assert(a.engine_set_material(e,8n,pane) && plan())
    assert.equal(surface()[1],0x2a123456)
    assert.equal(blended(),1)
    assert(surface()[4] && !surface()[3])
    assert(a.engine_set_material(e,8n,a.engine_cutout(e,pane,-1n)) && plan())
    assert.equal(surface()[3],0xffffffff)
    assert.equal(stat(16),64)
    assert(!stat(33) && !stat(17) && !stat(23))
    // Node 8 is the 300 mm sphere at scale 0.638. The optical density
    // normalizes the declared path to the physical diameter.
    const glass=a.engine_glass(e,0x80ffc0n,1520n,50n,100n)
    assert(glass && a.engine_set_material(e,8n,glass) && plan())
    const finish=new Float32Array(buffers[4],8*128+96,8)
    assert.equal(blended(),1)
    assert(!surface()[7] && !finish[2] && !finish[3] && !finish[5])
    assert(Math.abs(finish[1]-.05)<1e-6 && Math.abs(finish[4]-100/(600*.638))<1e-5, String(finish))
    assert(Math.abs(finish[6]-1.52)<1e-6 && Math.abs(finish[7]-.1)<1e-6)
    assert.equal(stat(23),1048584,"the first reflective surface installs the studio environment")
    assert(a.engine_set_material(e,8n,a.engine_glass(e,0x80ffc0n,1520n,50n,200n)) && plan())
    assert(Math.abs(finish[4]-200/(600*.638))<1e-5)
    assert.equal(stat(16),64)
    assert(!stat(33) && !stat(17) && !stat(23))
    assert(a.engine_set_material(e,8n,material) && plan())
    assert.equal(surface()[1],0xff123456)
    assert.equal(blended(),0)
    for (let i=2n; i<=64n; ++i) {
        assert(a.engine_refining(e) && plan())
        assert.equal(a.engine_preview_samples(e),i)
        assert.equal(stat(32),6)
        assert.equal(stat(10),544)
    }
    assert(!a.engine_refining(e) && plan())
    for (const field of [0,7,8,10,32,33,34]) assert.equal(stat(field),0)
    // An interactive size may shrink, and then must remain stable.
    assert(a.engine_limits(e,500n,0n,12000000n,60n))
    assert(a.engine_fit(e,640n,360n) && plan())
    const width=a.engine_width(e)
    assert(width>=320n && width<640n && stat(11)<=12000000 && stat(31))
    assert(a.engine_fit(e,640n,360n) && plan())
    assert.equal(a.engine_width(e),width)
    assert.equal(a.engine_preview_samples(e),2n)
    assert(a.engine_limits(e,500n,0n,0n,60n))
    const history=() => {
        const c=Number(a.engine_browser_rays(e))
        const u=new DataView(a.memory.buffer,c+704)
        const grid=u.getUint32(236,true)
        assert.deepEqual([stat(35),stat(36)],[grid&65535,grid>>>16])
        const dispatch=new DataView(a.memory.buffer,c)
        assert.deepEqual([stat(35),stat(36)],[dispatch.getUint32(48,true),dispatch.getUint32(56,true)])
        return [u.getUint32(228,true),u.getUint32(208,true),u.getUint32(212,true)]
    }
    assert(a.engine_fit(e,1440n,900n) && plan())
    const allocation=stat(20)
    assert.equal(history()[0],0,"new display starts with empty history")
    a.engine_interacting(e,1n)
    assert(a.engine_fit(e,1440n,900n) && plan())
    assert.equal(stat(35),1440,"a button press alone keeps the existing image")
    assert(!stat(32) && !stat(10))
    const pending=[]
    for (let i=0n;i<8n;i++) {
        assert(a.engine_camera(e,1n+i*8n,0n,5000n,0n,0n,0n,1900000n,10n,100000n))
        assert(a.engine_fit(e,1440n,900n) && plan())
        assert.equal(stat(32),6)
        assert.deepEqual(history(),[1,1440,900],"reproject a display-sized history on drag")
        assert(stat(35)>0 && stat(35)<1440 && stat(36)>0 && stat(36)<900)
        assert.equal(stat(20),allocation)
        pending.push(a.engine_browser_motion(e))
    }
    // Even the fourth callback is still four frames behind the renderer.
    for (const ticket of pending.slice(0,4)) assert(a.engine_browser_completed(e,ticket,80000n))
    const moving=stat(35)
    assert(a.engine_fit(e,1440n,900n) && plan())
    assert(!stat(32) && !stat(10) && stat(35)===moving,"late timing alone must not replace the image")
    assert(a.engine_camera(e,60n,0n,5000n,0n,0n,0n,1900000n,10n,100000n))
    assert(a.engine_fit(e,1440n,900n) && plan())
    const reduced=stat(35)
    assert(reduced<moving)
    assert.deepEqual(history(),[1,1440,900],"reproject after lowering the lighting density")
    for (const ticket of pending) assert(!a.engine_browser_completed(e,ticket,80000n))
    for (let i=0n;i<10n;i++) {
        assert(a.engine_camera(e,64n+i*8n,0n,5000n,0n,0n,0n,1900000n,10n,100000n))
        assert(a.engine_fit(e,1440n,900n) && plan())
        const ticket=a.engine_browser_motion(e)
        assert(a.engine_browser_completed(e,ticket,5000n))
        assert(!a.engine_browser_completed(e,ticket,5000n))
    }
    assert(a.engine_camera(e,144n,0n,5000n,0n,0n,0n,1900000n,10n,100000n))
    assert(a.engine_fit(e,1440n,900n) && plan())
    assert(stat(35)>reduced && a.engine_width(e)===1440n)
    a.engine_interacting(e,0n)
    assert(a.engine_fit(e,1440n,900n) && plan())
    assert.equal(a.engine_width(e),1440n)
    assert.deepEqual(history(),[1,1440,900],"release reuses the display history")
    assert.deepEqual([stat(35),stat(36)],[1440,900])
    assert.equal(stat(20),allocation)
    assert.equal(stat(33),0,"the resolution change alone does not rebuild geometry")
    assert(plan())
    assert.deepEqual(history(),[2,1440,900],"resume stationary samples on release")
    a.engine_interacting(e,1n)
    assert(a.engine_fit(e,1440n,900n) && plan())
    assert(a.engine_tint(e,8n,0x443322n))
    a.engine_interacting(e,0n)
    assert(a.engine_fit(e,1440n,900n) && plan())
    assert.equal(history()[0],0,"release with a material edit discards old lighting")
    assert(a.engine_browser_tracer(e,-1n) && !plan())
    assert.equal(a.engine_preview_reason(e),4n)
    assert.equal(a.engine_preview_method(e),1n)
    assert(a.engine_browser_attach(e,4n,1n) && a.engine_browser_tracer(e,134217728n))
    assert(plan() && stat(17)>0)
    a.engine_close(e)
    console.log("WebGPU mesh and scene bounds, threaded traversal, incremental uploads, convergence and fit passed")
}
