"""Ônix — pose sheet. Coordinates are density-2 texels relative to the soles."""
from dataclasses import dataclass
from math import cos, sin, radians, tau, sqrt


def rot(degrees):
    a = radians(degrees)
    return complex(cos(a), sin(a))


def joint(a, b, upper, lower, bend):
    """Knee/elbow, with a small allowance for perspective at full extension."""
    d = b - a
    n = max(.01, abs(d))
    u = d / n
    t = min(n, max(0, (upper * upper - lower * lower + n*n) / (2*n)))
    return a + u * complex(t, bend * sqrt(max(0, upper * upper - t*t)))


@dataclass
class Pose:
    # Positive angle pitches the spine toward screen right. 0 = standing.
    hip: complex = -2-55j
    lean: float = 9
    nod: float = 5
    near: complex = -18-6j
    far: complex = 17-6j
    boot: float = 0
    boot2: float = 0
    hand: complex = -8-47j
    hand2: complex = 27-54j
    mantle: float = 12     # angle of main scarf, measured down from horizontal
    drag: float = 0        # extension due to motion
    back: float = 129      # angle of slung sword
    wave: float = 0
    twist: float = 0
    fury: bool = False
    brace: bool = False
    grip: complex | None = None
    cut: float = 0
    depth: float = 1
    arc: int = -1
    rush: float = 0
    aim: float | None = None
    fire: int = -1
    gone: float = 0

    def bone(self, xy):
        return self.hip + xy * rot(self.lean)

    @property
    def neck(self):
        return self.bone(2.5-34j)

    @property
    def skull(self):
        return self.neck + rot(self.nod) * (2-8.8j)

    def shoulder(self, near):
        if near:
            return self.bone(-9-29j) + self.twist
        return self.bone(9-30j) - self.twist

    @property
    def sling(self):
        # A fixed scabbard latch behind the near shoulder. Bias away from the
        # back of the helmet when the blade is swept back into the slipstream.
        latch = self.bone(-11-25j) + rot(self.back) * 9 - 9j
        if self.gone:
            return complex(max(-36, latch.real), min(-21, latch.imag))
        # A stand-off from the cuirass keeps the hilt readable above the scarf;
        # swing the mount inward for wall clearance and horizontal flight.
        offset = max(0, min(17, 174-self.back, 121 + (latch+87*rot(self.back)).real))
        return latch - offset - 3j


COUNTS = dict(idle=8, walk=8, jump=5, fall=5, land=5, crouch=4, wall=6,
              dash=7, air_dash=7, melee=8, air_melee=8, death=6)
ANGLES = {'': 0, '_high': -44, '_up': -83, '_low': 44, '_down': 84}
for suffix in ANGLES:
    COUNTS['aim' + suffix] = 4
    COUNTS['shoot' + suffix] = 5
for action, count in list(COUNTS.items()):
    if action == 'death':
        break
    COUNTS['ult_' + action] = count


def pose(clip, i):
    ult = clip.startswith('ult_')
    name = clip.removeprefix('ult_')
    t = tau*i/COUNTS[name]
    a = sin(t)
    b = cos(t)
    p = Pose(fury=ult, wave=t)
    if name == 'idle':
        p.hip += .42j * a
        p.lean += .55*b + 3*ult
        p.nod += .8*a + 4*ult
        p.hand += complex(-.3*b, .65*a) + ult*(-3-2j)
        p.hand2 += complex(.5*a, -.55*b) + ult*(3-4j)
        p.mantle += 1.2*a - 8
        p.back -= .42*b + 4
    elif name == 'walk':
        # Catch, load, pass, flight. Both feet move through the *same* path,
        # separated by four exposures. Counter-rotation is applied at the chest.
        ankles = [25-8j, 4-6j, -19-7j, -37-15j, -38-29j, -23-34j, 4-24j, 20-22j]
        boots = [-12, 0, 7, 35, 66, 58, 25, 3]
        fists = [-30-59j, -33-60j, -13-52j, 12-56j, 30-68j, 35-74j, 20-65j, -3-55j]
        j = (i + 4) % 8
        k = i % 4
        p.hip = complex(-4, (-50, -46, -51, -55)[k] + 3*ult)
        p.lean = (21, 26, 24, 20)[k] + 9*ult
        p.nod = (5, 10, 9, 6)[k] + 4*ult
        p.near, p.far = ankles[i], ankles[j]
        p.boot, p.boot2 = boots[i], boots[j]
        p.hand, p.hand2 = fists[i] - 2, fists[j] + 14
        p.twist = -6*b - 2*a
        p.drag = .82 + .18*ult
        p.mantle = (-3, -9, -4, 1)[k]
        p.back = (142, 146, 144, 140)[k] + 9*ult
        p.wave = 2*t
    elif name in ('crouch', 'land'):
        # The first landing cel reaches for the floor. The second compresses;
        # the scarf only hits bottom on the third.
        if name == 'land':
            q = (.23, 1, .85, .32, 0)[i]
            p.mantle = (-33, -14, 11, 19, 12)[i]
            p.back = (130, 151, 150, 141, 129)[i]
        else:
            q = (.12, .52, .89, 1)[i]
            p.mantle = (9, 2, -3, 5)[i]
            p.back = (131, 139, 149, 151)[i]
        p.hip += (-3+26j)*q
        p.lean += 34*q
        p.nod += 10*q
        p.hand += (17+34j)*q
        p.hand2 += (9+28j)*q
        p.near -= (8+3j)*q
        p.boot = 35*q
        p.far += 6*q
        p.drag = .36*q
    elif name == 'jump':
        p.hip = [-4-42j, -2-56j, -1-62j, -3-60j, -6-56j][i]
        p.lean = (32, 17, 8, 10, 15)[i]
        p.nod = (0, -9, -14, -10, -1)[i]
        p.near = [-23-9j, -17-9j, -13-12j, -20-18j, -29-26j][i]
        p.far = [16-8j, 14-21j, 16-36j, 13-43j, 15-44j][i]
        p.boot, p.boot2 = (26, 44, 58, 64, 66)[i], (0, 5, 19, 28, 18)[i]
        p.hand = [-13-37j, -23-53j, -30-68j, -35-74j, -34-65j][i]
        p.hand2 = [30-57j, 33-80j, 29-100j, 34-100j, 40-80j][i]
        p.mantle = (2, 27, 39, 34, 14)[i]
        p.back = (149, 135, 124, 120, 129)[i]
        p.drag = .36
    elif name == 'fall':
        p.hip = [-6-55j, -5-54j, -5-52j, -4-50j, -3-49j][i]
        p.lean = (14, 9, 6, 3, 1)[i]
        p.nod = (6, 11, 15, 18, 17)[i]
        p.near = [-31-27j, -29-28j, -23-24j, -17-19j, -13-14j][i]
        p.far = [16-41j, 18-36j, 22-28j, 23-21j, 20-16j][i]
        p.boot, p.boot2 = (65, 62, 56, 49, 44)[i], (14, 10, 6, 4, 5)[i]
        p.hand = [-37-68j, -41-77j, -43-87j, -44-92j, -46-95j][i]
        p.hand2 = [41-78j, 43-72j, 45-69j, 43-68j, 42-65j][i]
        p.mantle = (0, -9, -14, -19, -24)[i]
        p.back = (133, 141, 149, 155, 159)[i]
        p.drag = (.3, .4, .48, .48, .43)[i]
    elif name == 'wall':
        p.brace = True
        p.hip = -15-54j + 1.6j*a
        p.lean, p.nod = 6 + 2*b, -6 + 2*a
        p.near, p.far = 6-36j + .45j*b, -24-13j - 1.4j*b
        p.boot, p.boot2 = -23, 47
        p.hand, p.hand2 = 15-79j, 15-110j
        p.back = 145 + 2*a
        p.mantle = -16 + 4*b
        p.drag = .24
    elif name in ('dash', 'air_dash'):
        air = name == 'air_dash'
        p.rush = (.25, .68, 1, 1, .77, .42, .12)[i]
        p.lean = (32, 54, 69, 73, 68, 54, 32)[i]
        p.nod = (9, 20, 26, 24, 20, 14, 8)[i]
        p.mantle = (-10, -6, 0, 3, 0, -5, -10)[i]
        p.back = (151, 163, 172, 174, 170, 162, 149)[i]
        p.drag = .4 + .84*p.rush
        p.hip = complex((0, 1, 4, 7, 7, 2, 0)[i], (-38, -35, -40, -42, -37, -33, -37)[i])
        p.near = [-29-9j, -41-12j, -48-24j, -47-32j, -43-25j, -39-11j, -26-10j][i]
        p.far = [23-6j, 19-11j, 1-17j, -16-18j, 3-15j, 25-8j, 27-6j][i]
        p.boot, p.boot2 = (29, 50, 68, 79, 72, 42, 33)[i], (0, 7, 30, 54, 30, 0, 0)[i]
        p.hand = [-9-28j, 8-34j, 22-35j, 28-35j, 31-34j, 25-27j, 11-20j][i]
        p.hand2 = [38-48j, 53-54j, 66-56j, 71-57j, 66-54j, 53-49j, 40-45j][i]
        if air:
            p.hip = complex(p.hip.real, (-55, -54, -49, -48, -48, -49, -52)[i])
            p.lean += 9
            p.near = p.hip + [-39+27j, -48+15j, -52+5j, -52+2j, -51+8j, -47+16j, -35+31j][i]
            p.far = [8-32j, -1-30j, -16-34j, -26-35j, -18-35j, 9-29j, 20-30j][i]
            p.boot = (68, 79, 87, 94, 85, 76, 66)[i]
            p.boot2 = (24, 40, 59, 67, 56, 30, 14)[i]
            p.hand = [-17-47j, -6-49j, -5-49j, -4-50j, -6-47j, -9-44j, -17-39j][i]
            p.hand2 += [4-21j, 6-21j, 8-11j, 7-8j, 6-13j, 5-18j, 4-25j][i]
    elif name in ('melee', 'air_melee'):
        air = name == 'air_melee'
        p.arc = i
        p.hip = complex((0, 4, 7, 8, 6, 2, -2, -4)[i], (-48, -45, -43, -42, -41, -44, -49, -54)[i])
        p.lean = (29, 33, 37, 40, 39, 28, 17, 10)[i]
        p.nod = (2, 7, 10, 16, 17, 13, 8, 4)[i]
        p.twist = (8, 9, 10, 11, 10, 7, 1, -3)[i]
        p.mantle = (-4, -11, -15, -11, -5, 4, 10, 13)[i]
        p.drag = (.81, .9, .86, .75, .57, .35, .25, .1)[i]
        p.near = [-27-7j, -30-8j, -33-9j, -34-10j, -33-10j, -29-8j, -22-6j, -18-6j][i]
        p.boot = (12, 21, 26, 30, 28, 19, 0, 0)[i]
        p.far = complex((32, 34, 35, 35, 35, 32, 27, 20)[i], -6)
        p.grip = [51-63j, 49-59j, 50-53j, 50-47j, 42-41j, 29-42j, 6-41j, -14-44j][i]
        p.cut = (-11, -3, 8, 18, 23, 66, 152, 163)[i]
        p.depth = (1, 1, 1, 1, 1, .42, .82, 1)[i]
        if air:
            p.hip = complex(p.hip.real, -56 + 5*sin(t*.6))
            p.near = [-32-30j, -37-29j, -39-29j, -37-30j, -33-32j, -29-35j, -25-30j, -20-22j][i]
            p.far = [12-45j, 15-41j, 18-37j, 20-34j, 17-31j, 15-27j, 17-24j, 17-21j][i]
            p.boot, p.boot2 = 65, 14
            p.grip -= (7, 6, 6, 7, 9, 11, 7, 5)[i]*1j
            p.cut += (0, 1, 3, 5, 6, 8, -3, -1)[i]
            p.depth = (1, 1, 1, 1, 1, .49, .8, 1)[i]
        # Both hands drive the cut; the rear hand lets go on the return.
        if i < 6:
            p.hand = p.grip - rot(p.cut)*8
            p.hand2 = p.grip - rot(p.cut)*20
        elif i == 6:
            p.grip, p.cut, p.depth = -10-55j - 6j*air, 154, .91
            p.hand = p.grip - rot(p.cut)*7
            p.hand2 = 21-43j - 6j*air
        else:
            p.grip, p.back = None, 139
            p.hand, p.hand2 = -22-66j, 27-51j - 6j*air
    elif name == 'death':
        p.gone = i/5
        p.hip = [-4-51j, -7-43j, -7-31j, -4-20j, -7-16j, -8-15j][i]
        p.lean = (-8, -20, -29, -49, -75, -86)[i]
        p.nod = (-15, -23, -8, -26, -60, -68)[i]
        p.near = [-18-6j, -16-6j, -9-6j, 12-6j, 30-6j, 41-6j][i]
        p.far = [20-6j, 25-6j, 26-6j, 26-6j, 30-6j, 32-6j][i]
        p.boot, p.boot2 = (0, 0, 1, -3, -12, -15)[i], (0, 0, -4, -11, -23, -31)[i]
        p.hand = [-17-44j, -24-31j, -30-17j, -34-8j, -11-7j, 1-7j][i]
        p.hand2 = [29-61j, 21-47j, 13-34j, -3-24j, 1-14j, 2-9j][i]
        p.back = (138, 151, 169, 179, 181, 180)[i]
        p.mantle = (13, 3, -15, -23, -26, -4)[i]
    else:
        shooting = name.startswith('shoot')
        end = ANGLES[name[5 if shooting else 3:]]
        q = (1, 1, .98, .85, .6)[i] if shooting else (.44, .74, .93, 1)[i]
        recoil = (0, 1, .57, 0, 0)[i] if shooting else 0
        p.fire = i if shooting else -1
        p.aim = (1-q)*27 + end*q - 8*recoil
        tilt = end / 84
        p.hip += (2j + tilt*1.8)*q - recoil*(2-1j)
        p.lean += (-3 + tilt*10)*q - 5*recoil
        p.nod += (tilt*34-3)*q - 7*recoil
        p.twist = -3*q
        p.back = 132 + 6*q + 3*recoil
        p.mantle = 8 - 6*recoil
        p.hand = -9-47j + q*(12-10j) - recoil*(4+2j)
        # Preserve clear air between the bow and visor even in the vertical poses.
        target = {0: 50-80j, -44: 43-101j, -83: 32-110j, 44: 46-60j, 84: 37-48j}[end]
        p.hand2 = (30-50j)*(1-q) + q*target - recoil*rot(end)*6
    return p
