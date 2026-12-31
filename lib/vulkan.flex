// Vulkan 1.2 compute and ray queries on Linux and Windows x64. Vulkan's
// fixed-width fields and handles have the same layout on both platforms.
// The compiler's FFI supplies the host calling convention.
import "ffi.flex";
import "platform/desktop.flex";
global vk_library=0;
global vk_instance=0;
global vk_physical=0;
global vk_device=0;
global vk_queue=0;
global vk_family=0;
global vk_status=0;
global vk_error=0;
global vk_allocations=0;
global vk_accelerations=0;
global vk_objects=0;
global vk_scratch_alignment=256;
global vk_pages=0;
global vk_reserved=0;
global vk_limit=0;
global vk_storage_range=0;
global vk_max_instances=0;
global vk_max_triangles=0;

// Small ABI records live as long as their device or allocation scope.
// Every page comes zeroed. Replaying a recorded frame needs no allocation.
fn vk_mem(bytes) {
    bytes=(bytes+7)& -8;
    if !vk_pages || load64(vk_pages+8)+bytes>load64(vk_pages+16) {
        let size=65536;if bytes>size-24 {size=bytes+24;}
        let p=alloc(size);
        store64(p,vk_pages);store64(p+8,24);store64(p+16,size);vk_pages=p;
    }
    let at=load64(vk_pages+8);store64(vk_pages+8,at+bytes);return vk_pages+at;
}
// Preserve an application's Vulkan handles while a different scene uses
// the synchronous adapter. The dynamic library itself is process-wide.
fn vk_save(p) {
    store64(p,vk_instance);store64(p+8,vk_physical);store64(p+16,vk_device);
    store64(p+24,vk_queue);store64(p+32,vk_family);store64(p+40,vk_status);store64(p+48,vk_error);
    store64(p+56,vk_allocations);store64(p+64,vk_accelerations);store64(p+72,vk_objects);
    store64(p+80,vk_scratch_alignment);store64(p+88,vk_pages);store64(p+96,vk_reserved);
    store64(p+104,vk_limit);store64(p+112,vk_storage_range);
    store64(p+120,vk_max_instances);store64(p+128,vk_max_triangles);return p;
}
fn vk_restore(p) {
    vk_instance=load64(p);vk_physical=load64(p+8);vk_device=load64(p+16);
    vk_queue=load64(p+24);vk_family=load64(p+32);vk_status=load64(p+40);vk_error=load64(p+48);
    vk_allocations=load64(p+56);vk_accelerations=load64(p+64);vk_objects=load64(p+72);
    vk_scratch_alignment=load64(p+80);vk_pages=load64(p+88);vk_reserved=load64(p+96);
    vk_limit=load64(p+104);vk_storage_range=load64(p+112);
    vk_max_instances=load64(p+120);vk_max_triangles=load64(p+128);return 1;
}
fn vk_u32(p,v) {let i=0;while i<4 {store8(p+i,v>>(i*8));i=i+1;}return 0;}
fn vk_get_u32(p) {return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);}
fn vk_struct(size,kind) {let p=vk_mem(size);vk_u32(p,kind);return p;}
fn vk_symbol(name) {
    if !vk_library {
        let loader=platform_vulkan_loader(platform_os());
        if loader {vk_library=ffi_open(loader);}
    }
    if !vk_library {vk_status=-10001;vk_error="Vulkan loader unavailable";return 0;}
    let p=ffi_symbol(vk_library,name);if p {return p;}
    let get=ffi_symbol(vk_library,"vkGetDeviceProcAddr");
    if vk_device && get {p=ffi_call(get,vk_device,name,0,0,0,0);if p {return p;}}
    get=ffi_symbol(vk_library,"vkGetInstanceProcAddr");
    if vk_instance && get {p=ffi_call(get,vk_instance,name,0,0,0,0);if p {return p;}}
    vk_status=-10002;vk_error=name;return 0;
}
fn vk_call(name,a,b,c,d,e,f) {
    let p=vk_symbol(name);if !p {return vk_status;}
    vk_status=ffi_call_i32(p,a,b,c,d,e,f);if vk_status {vk_error=name;}return vk_status;
}
fn vk_void(name,a,b,c,d,e,f) {
    let p=vk_symbol(name);if !p {return vk_status;}
    ffi_call(p,a,b,c,d,e,f);vk_status=0;return 0;
}
fn vk_address(name,a,b) {let p=vk_symbol(name);if !p {return 0;}return ffi_call(p,a,b,0,0,0,0);}
fn vk_keep(kind,handle) {
    let node=vk_mem(24);store64(node,vk_objects);store64(node+8,kind);store64(node+16,handle);vk_objects=node;return handle;
}
fn vk_ray_open(ordinal) {return vk_ray_select(ordinal,0);}
fn vk_ray_auto() {return vk_ray_select(0,1);}
fn vk_ray_select(ordinal,automatic) {
    if vk_instance || vk_device {vk_status=-10009;vk_error="Vulkan device already open; close it before reopening";return 0;}
    vk_status=0;vk_error=0;
    let app=vk_struct(48,0);store64(app+16,"Flexscript");vk_u32(app+44,4202496);
    let info=vk_struct(64,1);store64(info+24,app);let value=vk_mem(8);
    if vk_call("vkCreateInstance",info,0,value,0,0,0) {return 0;}vk_instance=load64(value);
    let count=vk_mem(8);if vk_call("vkEnumeratePhysicalDevices",vk_instance,count,0,0,0,0) {return 0;}
    if ordinal<0 || ordinal>=vk_get_u32(count) {vk_status=-10003;vk_error="Vulkan device ordinal unavailable";return 0;}
    let devices=vk_mem(vk_get_u32(count)*8);
    if vk_call("vkEnumeratePhysicalDevices",vk_instance,count,devices,0,0,0) {return 0;}
    // Loaders can list an integrated adapter first. Prefer a discrete
    // device, then try the integrated adapters in enumeration order.
    // An explicit ordinal retains its original meaning and device type.
    let type=automatic*2;
    while 1 {
        while ordinal<vk_get_u32(count) {
            vk_physical=load64(devices+ordinal*8);
            if vk_open_physical(type) {return vk_device;}
            if !automatic || vk_device {return 0;}
            ordinal=ordinal+1;
        }
        if type!=2 {return 0;}
        ordinal=0;type=1;
    }
}
fn vk_open_physical(required_type) {
    vk_status=0;vk_error=0;let count=vk_mem(8);let value=vk_mem(8);
    let properties=vk_struct(840,1000059001);let acceleration=vk_struct(64,1000150014);store64(properties+8,acceleration);
    if vk_void("vkGetPhysicalDeviceProperties2",vk_physical,properties,0,0,0,0) {return 0;}
    // VkPhysicalDeviceProperties follows the 16-byte pNext header.
    let type=vk_get_u32(properties+32);
    if required_type && (type!=required_type || vk_get_u32(properties+16)<4202496) {
        vk_status=-10011;vk_error="No Vulkan 1.2 hardware device";return 0;
    }
    vk_storage_range=vk_get_u32(properties+340);
    vk_max_instances=load64(acceleration+24);vk_max_triangles=load64(acceleration+32);
    vk_scratch_alignment=vk_get_u32(acceleration+56);
    let bda=vk_struct(32,1000257000);let asf=vk_struct(40,1000150013);
    let ray=vk_struct(24,1000348013);let sync=vk_struct(24,1000314007);
    store64(bda+8,asf);store64(asf+8,ray);store64(ray+8,sync);
    let features=vk_struct(240,1000059000);store64(features+8,bda);
    if vk_void("vkGetPhysicalDeviceFeatures2",vk_physical,features,0,0,0,0) {return 0;}
    if !vk_get_u32(bda+16) || !vk_get_u32(asf+16) || !vk_get_u32(ray+16) || !vk_get_u32(sync+16) {
        vk_status=-10004;vk_error="Device lacks buffer addresses, acceleration structures, ray queries or synchronization2";return 0;
    }
    // Enable only the features used here, clearing optional reported fields.
    vk_u32(bda+20,0);vk_u32(bda+24,0);let i=20;while i<40 {vk_u32(asf+i,0);i=i+4;}
    if vk_void("vkGetPhysicalDeviceQueueFamilyProperties",vk_physical,count,0,0,0,0) {return 0;}
    let families=vk_mem(vk_get_u32(count)*24);if vk_void("vkGetPhysicalDeviceQueueFamilyProperties",vk_physical,count,families,0,0,0) {return 0;}
    vk_family=-1;i=0;while i<vk_get_u32(count) {if vk_family<0 && (vk_get_u32(families+i*24)&2) {vk_family=i;}i=i+1;}
    if vk_family<0 {vk_status=-10005;vk_error="No compute queue";return 0;}
    let priority=vk_mem(4);vk_u32(priority,0x3f800000);let queue=vk_struct(40,2);
    vk_u32(queue+20,vk_family);vk_u32(queue+24,1);store64(queue+32,priority);
    let extensions=vk_mem(40);store64(extensions,"VK_KHR_acceleration_structure");store64(extensions+8,"VK_KHR_ray_query");
    store64(extensions+16,"VK_KHR_deferred_host_operations");store64(extensions+24,"VK_KHR_synchronization2");store64(extensions+32,"VK_KHR_push_descriptor");
    let create=vk_struct(72,3);store64(create+8,bda);vk_u32(create+20,1);store64(create+24,queue);
    vk_u32(create+48,5);store64(create+56,extensions);
    if vk_call("vkCreateDevice",vk_physical,create,0,value,0,0) {return 0;}vk_device=load64(value);
    if vk_void("vkGetDeviceQueue",vk_device,vk_family,0,value,0,0) {return 0;}vk_queue=load64(value);return vk_device;
}
fn vk_device_name() {
    let properties=vk_mem(1024);if vk_void("vkGetPhysicalDeviceProperties",vk_physical,properties,0,0,0,0) {return 0;}return properties+20;
}
// Buffer record: VkBuffer, VkDeviceMemory, mapped pointer, device address, bytes.
fn vk_buffer(bytes,usage,host) {return vk_buffer_prefer(bytes,usage,host,0);}
// Prefer device-local mappings for read-mostly scene data, cached mappings
// for readback. Either can fall back to ordinary host-coherent memory.
fn vk_buffer_prefer(bytes,usage,host,preferred) {
    let info=vk_struct(56,12);store64(info+24,bytes);vk_u32(info+32,usage);
    let value=vk_mem(8);if vk_call("vkCreateBuffer",vk_device,info,0,value,0,0) {return 0;}
    let record=vk_mem(48);store64(record,load64(value));store64(record+32,bytes);
    let node=vk_mem(16);store64(node,vk_allocations);store64(node+8,record);vk_allocations=node;
    let req=vk_mem(24);if vk_void("vkGetBufferMemoryRequirements",vk_device,load64(record),req,0,0,0) {return 0;}
    if vk_limit && load64(req)>vk_limit-vk_reserved {
        vk_status=-10012;vk_error="Vulkan storage budget exceeded";return 0;
    }
    let memory=vk_mem(520);if vk_void("vkGetPhysicalDeviceMemoryProperties",vk_physical,memory,0,0,0,0) {return 0;}
    let bits=vk_get_u32(req+16);let wanted=1;if host {wanted=6;}
    let i=0;let selected=-1;while i<vk_get_u32(memory) {
        let flags=vk_get_u32(memory+4+i*8);
        if (bits&(1<<i)) && (flags&wanted)==wanted {
            if selected<0 {selected=i;}
            if (flags&preferred)==preferred {selected=i;i=vk_get_u32(memory);}
        }
        i=i+1;
    }
    if selected<0 {vk_status=-10006;vk_error="No compatible Vulkan memory type";return 0;}
    let allocate=vk_struct(32,5);store64(allocate+16,load64(req));vk_u32(allocate+24,selected);
    if usage&0x20000 {let flags=vk_struct(24,1000060000);vk_u32(flags+16,2);store64(allocate+8,flags);}
    if vk_call("vkAllocateMemory",vk_device,allocate,0,value,0,0) {return 0;}store64(record+8,load64(value));
    vk_reserved=vk_reserved+load64(req);
    if vk_call("vkBindBufferMemory",vk_device,load64(record),load64(value),0,0,0) {return 0;}
    if host {
        if vk_call("vkMapMemory",vk_device,load64(record+8),0,bytes,0,value) {return 0;}store64(record+16,load64(value));
    }
    if usage&0x20000 {let address=vk_struct(24,1000244001);store64(address+16,load64(record));store64(record+24,vk_address("vkGetBufferDeviceAddress",vk_device,address));}
    return record;
}
fn vk_commands() {return vk_record(1);}
fn vk_record(once) {
    let pool=vk_struct(24,39);vk_u32(pool+16,2);vk_u32(pool+20,vk_family);let value=vk_mem(8);
    if vk_call("vkCreateCommandPool",vk_device,pool,0,value,0,0) {return 0;}
    let handle=vk_keep(1,load64(value));let allocate=vk_struct(32,40);store64(allocate+16,handle);vk_u32(allocate+28,1);
    if vk_call("vkAllocateCommandBuffers",vk_device,allocate,value,0,0,0) {return 0;}
    let cmd=load64(value);let begin=vk_struct(32,42);vk_u32(begin+16,once);
    if vk_call("vkBeginCommandBuffer",cmd,begin,0,0,0,0) {return 0;}return cmd;
}
fn vk_barrier_info() {
    let barrier=vk_struct(48,1000314000);store64(barrier+16,0x10000);store64(barrier+24,0x10000);
    store64(barrier+32,0x14000);store64(barrier+40,0x1a000);
    let dep=vk_struct(64,1000314003);vk_u32(dep+20,1);store64(dep+24,barrier);
    return dep;
}
fn vk_barrier(cmd) {return vk_void("vkCmdPipelineBarrier2KHR",cmd,vk_barrier_info(),0,0,0,0);}
// UpdateBuffer copies its source into the command before returning.
// Both offsets and lengths are in bytes and must be word-aligned.
fn vk_update(cmd,buffer,offset,data,length) {
    if offset<0 || length<=0 || length>load64(buffer+32)-offset || ((offset|length)&3) {return -1;}
    while length {
        let n=length;if n>65536 {n=65536;}
        if vk_void("vkCmdUpdateBuffer",cmd,load64(buffer),offset,n,data,0) {return vk_status;}
        length=length-n;data=data+n;offset=offset+n;
    }
    return 0;
}
// Two reusable command buffers can share one completion wait. The
// caller owns 88 scratch bytes and can vary the optional first command.
fn vk_execute(submit,first,cmd) {
    store64(submit+72,first);store64(submit+80,cmd);
    vk_u32(submit+40,1+(first!=0));store64(submit+48,submit+80-8*(first!=0));
    if vk_call("vkQueueSubmit",vk_queue,1,submit,0,0,0) {return vk_status;}
    return vk_call("vkQueueWaitIdle",vk_queue,0,0,0,0,0);
}
fn vk_submit(cmd) {
    if vk_call("vkEndCommandBuffer",cmd,0,0,0,0,0) {return vk_status;}
    return vk_execute(vk_struct(88,4),0,cmd);
}
// Build record followed by sizes, range and a pointer to that range.
// Separating the size query lets many meshes share storage and scratch.
fn vk_build_plan(geometry,kind,primitives,flags) {
    if !geometry || (kind!=0 && kind!=1) || primitives<1 || primitives>4294967295 ||
       (!kind && primitives>vk_max_instances) || (kind && primitives>vk_max_triangles) {
        vk_status=-10010;vk_error="Invalid acceleration-structure geometry";return 0;
    }
    let build=vk_struct(144,1000150000);vk_u32(build+16,kind);vk_u32(build+20,flags);
    vk_u32(build+48,1);store64(build+56,geometry);
    vk_u32(build+120,primitives);store64(build+136,build+120);vk_u32(build+80,1000150020);
    if vk_void("vkGetAccelerationStructureBuildSizesKHR",vk_device,0,build,build+120,build+80,0) {return 0;}
    return build;
}
fn vk_build_bind(build,buffer,offset,scratch) {
    let create=vk_struct(64,1000150017);store64(create+24,load64(buffer));store64(create+32,offset);
    store64(create+40,load64(build+96));vk_u32(create+48,vk_get_u32(build+16));
    let value=vk_mem(8);if vk_call("vkCreateAccelerationStructureKHR",vk_device,create,0,value,0,0) {return 0;}
    let acceleration=load64(value);let node=vk_mem(16);store64(node,vk_accelerations);store64(node+8,acceleration);vk_accelerations=node;
    let alignment=vk_scratch_alignment;
    store64(build+40,acceleration);store64(build+72,(load64(scratch+24)+alignment-1)&(-alignment));
    return acceleration;
}
fn vk_build_record(cmd,build) {
    return vk_void("vkCmdBuildAccelerationStructuresKHR",cmd,1,build,build+136,0,0);
}
fn vk_acceleration(geometry,kind,primitives) {
    let build=vk_build_plan(geometry,kind,primitives,1);if !build {return 0;}
    let buffer=vk_buffer(load64(build+96),0x100000|0x20000,0);if !buffer {return 0;}
    let scratch=vk_buffer(load64(build+112)+vk_scratch_alignment,0x20|0x20000,0);if !scratch {return 0;}
    let acceleration=vk_build_bind(build,buffer,0,scratch);if !acceleration {return 0;}
    let cmd=vk_commands();if !cmd || vk_build_record(cmd,build) {return 0;}
    if vk_barrier(cmd) || vk_submit(cmd) {return 0;}return acceleration;
}
fn vk_acceleration_address(acceleration) {
    let info=vk_struct(24,1000150002);store64(info+16,acceleration);return vk_address("vkGetAccelerationStructureDeviceAddressKHR",vk_device,info);
}
fn vk_triangle_geometry(vertices,stride,count) {
    let g=vk_struct(96,1000150006);vk_u32(g+88,1);let t=g+24;vk_u32(t,1000150005);
    vk_u32(t+16,106);store64(t+24,load64(vertices+24));store64(t+32,stride);vk_u32(t+40,count-1);vk_u32(t+44,1000165000);return g;
}
fn vk_instance_geometry(instances) {
    let g=vk_struct(96,1000150006);vk_u32(g+16,2);vk_u32(g+24,1000150004);store64(g+48,load64(instances+24));return g;
}
fn vk_instance_identity(pointer,acceleration) {
    let i=0;while i<64 {store8(pointer+i,0);i=i+1;}
    vk_u32(pointer,0x3f800000);vk_u32(pointer+20,0x3f800000);vk_u32(pointer+40,0x3f800000);
    vk_u32(pointer+48,0xff000000);vk_u32(pointer+52,0x01000000);store64(pointer+56,vk_acceleration_address(acceleration));return 0;
}
// A compute pipeline with a push acceleration-structure descriptor at binding 0
// and a storage buffer at binding 1. Shader entry point is main.
// Record: pipeline, pipeline layout, descriptor layout, shader module.
fn vk_ray_pipeline(spirv,bytes) {return vk_ray_program(spirv,bytes,1);}
fn vk_ray_program(spirv,bytes,n) {return vk_ray_specialize(spirv,bytes,n,-1,0);}
// Optionally specialize a single 32-bit shader constant at pipeline
// creation. A negative ID leaves all shader defaults in place.
fn vk_ray_specialize(spirv,bytes,n,id,constant) {
    if n<1 || n>4 || bytes<20 || bytes%4 || vk_get_u32(spirv)!=0x07230203 {vk_status=-10007;vk_error="Invalid ray program";return 0;}
    let value=vk_mem(8);let bindings=vk_mem(24*(n+1));let i=0;
    while i<=n {
        let b=bindings+24*i;vk_u32(b,i);vk_u32(b+4,7);vk_u32(b+8,1);vk_u32(b+12,32);i=i+1;
    }
    vk_u32(bindings+4,1000150000);
    let descriptors=vk_struct(32,32);vk_u32(descriptors+16,1);vk_u32(descriptors+20,n+1);store64(descriptors+24,bindings);
    if vk_call("vkCreateDescriptorSetLayout",vk_device,descriptors,0,value,0,0) {return 0;}let ds=vk_keep(2,load64(value));
    let sets=vk_mem(8);store64(sets,ds);let layout=vk_struct(48,30);vk_u32(layout+20,1);store64(layout+24,sets);
    if vk_call("vkCreatePipelineLayout",vk_device,layout,0,value,0,0) {return 0;}let pl=vk_keep(3,load64(value));
    let shader=vk_struct(40,16);store64(shader+24,bytes);store64(shader+32,spirv);
    if vk_call("vkCreateShaderModule",vk_device,shader,0,value,0,0) {return 0;}let sm=vk_keep(4,load64(value));
    let info=vk_struct(96,29);vk_u32(info+24,18);vk_u32(info+44,32);store64(info+48,sm);store64(info+56,"main");store64(info+72,pl);vk_u32(info+88,-1);
    if id>=0 {
        let spec=vk_mem(56);let entry=spec+32;let data=spec+48;
        vk_u32(entry,id);vk_u32(entry+4,0);store64(entry+8,4);vk_u32(data,constant);
        vk_u32(spec,1);store64(spec+8,entry);store64(spec+16,4);store64(spec+24,data);
        store64(info+64,spec);
    }
    if vk_call("vkCreateComputePipelines",vk_device,0,1,info,0,value) {return 0;}let pipeline=vk_keep(5,load64(value));
    let record=vk_mem(40);store64(record+32,n);store64(record,pipeline);store64(record+8,pl);store64(record+16,ds);store64(record+24,sm);return record;
}
// Record without submitting so a producer, its filters and the final
// readback can run with GPU barriers and one host synchronization.
fn vk_ray_record(cmd,pipeline,acceleration,buffers,x,y,z) {
    if x<1 || y<1 || z<1 || x>65535 || y>65535 || z>65535 {vk_status=-10008;vk_error="Invalid dispatch dimensions";return vk_status;}
    if vk_void("vkCmdBindPipeline",cmd,1,load64(pipeline),0,0,0) {return vk_status;}
    let n=load64(pipeline+32);
    let writes=vk_struct(64*(n+1),35);let as=vk_struct(32,1000150007);let handle=vk_mem(8);store64(handle,acceleration);vk_u32(as+16,1);store64(as+24,handle);
    store64(writes+8,as);vk_u32(writes+32,1);vk_u32(writes+36,1000150000);
    let i=0;
    while i<n {
        let w=writes+64*(i+1);let output=load64(buffers+i*8);
        vk_u32(w,35);vk_u32(w+24,i+1);vk_u32(w+32,1);vk_u32(w+36,7);
        let b=vk_mem(24);store64(b,load64(output));store64(b+16,load64(output+32));store64(w+48,b);
        i=i+1;
    }
    if vk_void("vkCmdPushDescriptorSetKHR",cmd,1,load64(pipeline+8),0,n+1,writes) {return vk_status;}
    if vk_void("vkCmdDispatch",cmd,x,y,z,0,0) {return vk_status;}
    return vk_barrier(cmd);
}
fn vk_ray_dispatch(pipeline,acceleration,output,x,y,z) {
    if !pipeline || load64(pipeline+32)!=1 || !output {vk_status=-10007;vk_error="Expected a single ray output";return vk_status;}
    let cmd=vk_commands();if !cmd {return vk_status;}
    let buffers=vk_mem(8);store64(buffers,output);
    if vk_ray_record(cmd,pipeline,acceleration,buffers,x,y,z) {return vk_status;}
    return vk_submit(cmd);
}
// Stack-like lifetimes. Mark only between calls, and discard after the
// last submission has completed. A mark occupies 40 caller-owned bytes.
fn vk_mark(p) {
    store64(p,vk_objects);store64(p+8,vk_accelerations);store64(p+16,vk_allocations);
    store64(p+24,vk_pages);store64(p+32,vk_reserved);
    // Start the scope on its own page, leaving earlier records intact.
    if vk_pages {store64(vk_pages+8,load64(vk_pages+16));}
    return p;
}
fn vk_discard(p) {
    let objects=0;let structures=0;let buffers=0;let pages=0;let reserved=0;
    if p {
        objects=load64(p);structures=load64(p+8);buffers=load64(p+16);
        pages=load64(p+24);reserved=load64(p+32);
    }
    while vk_objects!=objects {
        let kind=load64(vk_objects+8);let name="vkDestroyCommandPool";
        if kind==2 {name="vkDestroyDescriptorSetLayout";}else if kind==3 {name="vkDestroyPipelineLayout";}
        else if kind==4 {name="vkDestroyShaderModule";}else if kind==5 {name="vkDestroyPipeline";}
        vk_void(name,vk_device,load64(vk_objects+16),0,0,0,0);vk_objects=load64(vk_objects);
    }
    while vk_accelerations!=structures {
        vk_void("vkDestroyAccelerationStructureKHR",vk_device,load64(vk_accelerations+8),0,0,0,0);
        vk_accelerations=load64(vk_accelerations);
    }
    while vk_allocations!=buffers {
        let b=load64(vk_allocations+8);if load64(b+16) {vk_void("vkUnmapMemory",vk_device,load64(b+8),0,0,0,0);}
        if load64(b) {vk_void("vkDestroyBuffer",vk_device,load64(b),0,0,0,0);}
        if load64(b+8) {vk_void("vkFreeMemory",vk_device,load64(b+8),0,0,0,0);}
        vk_allocations=load64(vk_allocations);
    }
    while vk_pages!=pages {
        let page=vk_pages;vk_pages=load64(page);syscall(11,page,load64(page+16),0,0,0,0);
    }
    vk_reserved=reserved;return 0;
}
fn vk_close() {
    if vk_device {vk_call("vkDeviceWaitIdle",vk_device,0,0,0,0,0);}
    vk_discard(0);
    if vk_device {vk_void("vkDestroyDevice",vk_device,0,0,0,0,0);vk_device=0;}
    if vk_instance {vk_void("vkDestroyInstance",vk_instance,0,0,0,0,0);vk_instance=0;}
    vk_queue=0;vk_physical=0;vk_limit=0;return 0;
}
