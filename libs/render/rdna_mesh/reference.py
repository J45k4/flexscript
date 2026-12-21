"""Exact CPU Moller-Trumbore oracle for test.flex."""
from random import Random
from struct import pack
from sys import argv, stdout

hardware = "--hardware" in argv

Q = 65536
rng = Random(42)


def sub(a, b):
    return tuple(x-y for x, y in zip(a, b))


def dot(a, b):
    return sum(x*y for x, y in zip(a, b))


def cross(a, b):
    x, y, z = a
    i, j, k = b
    return y*k-z*j, z*i-x*k, x*j-y*i


def brute(tris, ray):
    o, d = ray[:3], ray[3:]
    best = 1 << 32
    result = 0
    for index, tri in enumerate(tris):
        a = tri[:3]
        e = sub(tri[3:6], a)
        f = sub(tri[6:9], a)
        h = cross(d, f)
        det = dot(e, h)
        if not det:
            continue
        s = sub(o, a)
        q = cross(s, e)
        u, v = dot(s, h), dot(d, q)
        if min(u*det, v*det, (det-u-v)*det) < 0:
            continue
        t = Q*dot(f, q)//det
        if 0 < t < best:
            best = t
            result = t | tri[9] << 32 | index << 48
    return result


def case(tris, rays):
    rays = (rays*64)[:((len(rays)+63)//64)*64]
    write = stdout.buffer.write
    write(pack('<QQ', len(tris), len(rays)))
    for tri in tris:
        write(pack('<10q', *tri))
    for ray in rays:
        write(pack('<6q', *ray))
    answers = {ray: brute(tris, ray) for ray in set(rays)}
    for ray in rays:
        write(pack('<Q', answers[ray]))


def face(z, mat):
    return (-Q, -Q, z, Q, -Q, z, 0, Q, z, mat)


rays = [(0, 0, -Q, 0, 0, Q), (0, 0, Q, 0, 0, -Q),
        (0, 0, 0, 0, 0, Q), (0, 0, -1, Q, 0, 0),
        (-Q, 0, -1, Q, 0, 1), (-Q, 0, 1, Q, 0, -1),
        (0, Q, -Q, 0, 0, Q), (Q, Q, -Q, 0, 0, Q)]
if hardware:
    # BVH4 uses a half-open edge rule. Leave exact shared-vertex and
    # sub-FP32 determinant cases to the integer traversal.
    rays[6] = (0, Q//2, -Q, 0, 0, Q)
case([], rays)
case([face(0, 65535)], rays)
case([face(2*Q, 1), face(0, 4), face(0, 3), (0,)*9+(8,)], rays)
for scale in (2*Q, 4095*Q):
    def point():
        return tuple(rng.randint(-scale, scale) for _ in range(3))
    scene = [point()+point()+point()+(i+1,) for i in range(67)]
    directions = [(0, 0, Q), (-Q, 0, 0), (1, -Q, 0), (37837, -37837, 37837)]
    case(scene, [point()+rng.choice(directions) for _ in range(512)])
# A determinant of one, exactly parallel, then reversed winding.
thin = (0, 0, 0, Q-1, 1, 0, 0, Q, 1, 55)
grazing = [(-Q, -1, 0, Q, 1, 0), (1-Q, -1, 0, Q-1, 1, 0)]
if not hardware:
    case([thin], grazing)
    case([thin[:3]+thin[6:9]+thin[3:6]+(56,)], grazing)
# Last possible original index, negative packed word, and many equal keys.
case([face(2*Q, 1)]*65534+[face(0, 65535)], rays[:1])
