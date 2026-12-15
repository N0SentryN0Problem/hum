--@name Rebel Juggernaut
--@author you
--@shared

-------------------------------------------------------------------------------
-- PUT YOUR LINKS HERE (one direct link for each file, inside the "")
-------------------------------------------------------------------------------
local JUGGERNAUT_OBJ = ""   -- juggernaut.obj
local MINIGUN_OBJ    = ""   -- minigun.obj

local TEXTURE_URLS = {
    camo    = "",   -- tex_camo.png     (clothes and face)
    helmet  = "",   -- tex_helmet.png
    vest    = "",   -- tex_vest.png     (vest and gloves)
    armor   = "",   -- tex_armor.png    (big armor plates)
    legpads = "",   -- tex_legpads.png
    minigun = ""    -- tex_minigun.png
}

-- settings ------------------------------------------------------------------
local MAX_HP       = 20000   -- health
local REGEN        = 250     -- health healed every second
local RESPAWN_TIME = 6
local WALK_SPEED   = 110
local RUN_SPEED    = 210
local CROUCH_SPEED = 60
local JUMP_POWER   = 290
local DAMAGE       = 16      -- minigun damage per bullet (wire turret)
local FIRE_DELAY   = 0.05
local SPREAD       = 0.025
local AI_RANGE     = 2500    -- how far the AI looks for NPCs
local AI_COMMAND   = "!ai"   -- type in chat: AI on / off

-- NPCs the AI will NOT shoot. Remove a line if you want him to attack it too.
local FRIENDLY = {
    npc_citizen = true, npc_alyx = true, npc_barney = true, npc_kleiner = true,
    npc_eli = true, npc_mossman = true, npc_monk = true, npc_vortigaunt = true,
    npc_dog = true, npc_magnusson = true, npc_gman = true, npc_breen = true,
    npc_bullseye = true
}

-- key bits sent from client to server
local DROOP_ANGLE = 22    -- how far the minigun hangs down when not spinning (degrees)
local K_W, K_S, K_A, K_D, K_JUMP, K_CROUCH, K_RUN, K_FIRE = 1, 2, 4, 8, 16, 32, 64, 128

-- camera (used by both sides, so the crosshair and the bullets agree)
local function cameraPos(feet, ang, crouch)
    local pivot = feet + Vector(0, 0, 80 - 16 * crouch)
    local want = pivot - ang:getForward() * 120 + ang:getRight() * 30
    local tr = trace.line(pivot, want, nil, MASK.SOLID_BRUSHONLY)
    return tr.Hit and (tr.HitPos + tr.HitNormal * 5) or want
end

local function has(keys, bitv) return bit.band(keys, bitv) ~= 0 end
local function approach(a, b, step)
    if a < b then return math.min(a + step, b) end
    return math.max(a - step, b)
end

if SERVER then
    ---------------------------------------------------------------------------
    -- SERVER: movement, physics, AI, health, wire turret
    ---------------------------------------------------------------------------
    enableHud(owner(), true)   -- needed for camera and control lock

    local function groundAt(p)
        local tr = trace.line(p + Vector(0, 0, 60), p - Vector(0, 0, 2000),
            nil, MASK.SOLID_BRUSHONLY)
        return tr.Hit and tr.HitPos or p
    end

    local spawnPos = groundAt(chip():getPos() + Vector(80, 0, 10))
    local J = {
        pos = spawnPos, yaw = 0, pitch = 0, vz = 0, ground = true,
        crouch = 0, hp = MAX_HP, dead = false, firing = false, keys = 0
    }
    local controller = nil
    local boxes, turret = {}, nil
    local mine = {}            -- entities that traces must ignore

    local function hide(e)
        e:setMaterial("models/effects/vol_light001")
        e:setDrawShadow(false)
    end

    local function makeBody()
        for i = 1, 2 do
            local b = prop.create(J.pos + Vector(0, 0, 18 + (i - 1) * 36), Angle(),
                "models/hunter/blocks/cube075x075x075.mdl", true)
            hide(b)
            b:setCollisionGroup(11)   -- bullets hit it, players walk through
            boxes[i] = b
        end
        turret = prop.createSent(J.pos + Vector(0, 0, 50), Angle(), "gmod_wire_turret", true, {
            Model = "models/weapons/w_smg1.mdl",
            delay = FIRE_DELAY,
            damage = DAMAGE,
            force = 4,
            sound = "weapons/ar2/fire1.wav",
            numbullets = 1,
            spread = SPREAD,
            tracer = "Tracer",
            tracernum = 1
        })
        hide(turret)
        turret:setSolid(false)
        mine = { chip(), owner(), turret, boxes[1], boxes[2] }
    end
    timer.simple(0.5, makeBody)

    local function hull(a, b, height)
        return trace.hull(a, b, Vector(-13, -13, 0), Vector(13, 13, height), mine, MASK.PLAYERSOLID)
    end

    local function setFire(on)
        if not isValid(turret) or J.firing == on then return end
        J.firing = on
        wire.triggerInput(turret, "Fire", on and 1 or 0)
    end

    local function move(dt, wish, speed, jump, crouchWanted)
        -- stand up only if there is room
        if not crouchWanted and J.crouch > 0.5 then
            if hull(J.pos + Vector(0, 0, 2), J.pos + Vector(0, 0, 3), 72).Hit then crouchWanted = true end
        end
        J.crouch = approach(J.crouch, crouchWanted and 1 or 0, dt * 5)
        local h = J.crouch > 0.5 and 52 or 72

        -- horizontal movement with sliding along walls
        local delta = wish * (speed * dt)
        if delta:getLength2D() > 0.01 then
            local lift = Vector(0, 0, J.ground and 18 or 1)   -- step over stairs
            for _ = 1, 2 do
                local tr = hull(J.pos + lift, J.pos + lift + delta, h - 18)
                if tr.StartSolid then break end
                if not tr.Hit then J.pos = J.pos + delta break end
                local n = Vector(tr.HitNormal[1], tr.HitNormal[2], 0):getNormalized()
                J.pos = J.pos + delta * math.max(tr.Fraction - 0.05, 0)
                delta = delta - n * delta:dot(n)
            end
        end

        -- jump and gravity
        if jump and J.ground and J.crouch < 0.5 then
            J.vz = JUMP_POWER
            J.ground = false
        end
        if J.ground then
            local tr = hull(J.pos + Vector(0, 0, 18), J.pos - Vector(0, 0, 20), 30)
            if tr.Hit and not tr.StartSolid then J.pos = tr.HitPos
            elseif not tr.Hit then J.ground = false J.vz = 0 end
        else
            J.vz = J.vz - 600 * dt
            local target = J.pos + Vector(0, 0, J.vz * dt)
            local tr = hull(J.pos, target, h)
            if tr.Hit and not tr.StartSolid then
                J.pos = tr.HitPos
                if J.vz < 0 then J.ground = true end
                J.vz = 0
            else
                J.pos = target
            end
        end
    end

    -- where the minigun muzzle is
    local function muzzle()
        local torso = J.pos + Vector(0, 0, 36 - 16.6 * J.crouch)
        local p = localToWorld(Vector(42, -8, 5), Angle(), torso, Angle(J.pitch, J.yaw, 0))
        return p
    end

    local function aimTurret(target)
        if not isValid(turret) then return end
        local m = muzzle()
        local dir = (target - m):getNormalized()
        turret:setPos(m - dir * 10)
        turret:setAngles(dir:getAngle())
    end

    local function controlled(dt)
        local ang = controller:getEyeAngles()
        local k = J.keys
        J.yaw = ang[2]
        J.pitch = math.clamp(ang[1], -40, 40)

        local flat = Angle(0, J.yaw, 0)
        local wish = Vector()
        if has(k, K_W) then wish = wish + flat:getForward() end
        if has(k, K_S) then wish = wish - flat:getForward() end
        if has(k, K_D) then wish = wish + flat:getRight() end
        if has(k, K_A) then wish = wish - flat:getRight() end
        wish = wish:getNormalized()

        local speed = has(k, K_RUN) and RUN_SPEED or WALK_SPEED
        if J.crouch > 0.5 then speed = CROUCH_SPEED end
        if has(k, K_FIRE) then speed = speed * 0.6 end
        move(dt, wish, speed, has(k, K_JUMP), has(k, K_CROUCH))

        -- aim where the crosshair points
        local cam = cameraPos(J.pos, ang, J.crouch)
        local far = cam + ang:getForward() * 8000
        local tr = trace.line(cam, far, mine)
        local target = tr.Hit and tr.HitPos or far
        if target:getDistance(muzzle()) < 60 then target = muzzle() + ang:getForward() * 200 end
        aimTurret(target)
        setFire(has(k, K_FIRE))
    end

    -- simple AI ---------------------------------------------------------------
    local aiOn = false
    local enemy, enemyVisible, nextThink, wanderTo, wanderTime = nil, false, 0, nil, 0
    local stuckTime, stuckPos = 0, J.pos

    local function eyePos() return J.pos + Vector(0, 0, 55) end

    local function canSee(e)
        local center = e:localToWorld(e:obbCenter())
        local tr = trace.line(eyePos(), center, mine)
        return not tr.Hit or tr.Entity == e
    end

    -- nearest NPC he can see; if he sees none, the nearest one to walk to
    local function lookForEnemy()
        local seen, seenDist = nil, AI_RANGE
        local near, nearDist = nil, AI_RANGE
        for _, e in ipairs(find.byClass("npc_*")) do
            if e:isNPC() and not FRIENDLY[e:getClass()] and e:getHealth() > 0 then
                local d = e:getPos():getDistance(J.pos)
                if d < nearDist then near, nearDist = e, d end
                if d < seenDist and canSee(e) then seen, seenDist = e, d end
            end
        end
        if seen then return seen, true end
        return near, false
    end

    -- walk, and jump if something is in the way
    local function walk(dt, wish, speed)
        local jump = false
        if wish:getLength2D() > 0.1 then
            local now = timer.curtime()
            if now - stuckTime > 1 then
                -- only if he was walking the whole last second
                jump = now - stuckTime < 1.5 and J.pos:getDistance(stuckPos) < 20
                stuckTime, stuckPos = now, J.pos
            end
        end
        move(dt, wish, speed, jump, false)
    end

    local function ai(dt)
        if not aiOn then
            J.pitch = 0
            move(dt, Vector(), 0, false, false)
            setFire(false)
            return
        end
        local now = timer.curtime()
        if now >= nextThink then
            nextThink = now + 0.7
            enemy, enemyVisible = lookForEnemy()
        end

        if enemy and isValid(enemy) and enemy:getHealth() > 0 then
            local center = enemy:localToWorld(enemy:obbCenter())
            local ang = (center - muzzle()):getAngle()
            J.yaw = ang[2]
            J.pitch = enemyVisible and math.clamp(math.normalizeAngle(ang[1]), -40, 40) or 0
            local d = center:getDistance(J.pos)
            local wish = Vector()
            if not enemyVisible or d > 600 then wish = Angle(0, J.yaw, 0):getForward() end
            walk(dt, wish, enemyVisible and WALK_SPEED or RUN_SPEED)
            if enemyVisible then aimTurret(center) end
            setFire(enemyVisible)
            return
        end

        -- no NPCs: patrol around the spawn point
        enemy = nil
        setFire(false)
        J.pitch = 0
        if now >= wanderTime then
            wanderTime = now + math.rand(3, 7)
            if math.random() < 0.6 then
                wanderTo = spawnPos + Vector(math.rand(-250, 250), math.rand(-250, 250), 0)
            else
                wanderTo = nil
            end
        end
        local wish = Vector()
        if wanderTo then
            local to = wanderTo - J.pos
            to = Vector(to[1], to[2], 0)
            if to:getLength2D() > 30 then
                wish = to:getNormalized()
                J.yaw = wish:getAngle()[2]
            else
                wanderTo = nil
            end
        end
        walk(dt, wish, WALK_SPEED * 0.6)
    end

    -- chat command ------------------------------------------------------------
    hook.add("PlayerSay", "jugg_chat", function(ply, text)
        if ply ~= owner() or string.lower(string.trim(text)) ~= AI_COMMAND then return end
        aiOn = not aiOn
        enemy, nextThink, wanderTime = nil, 0, 0
        if not controller then setFire(false) end
        print(aiOn and "Juggernaut AI: ON" or "Juggernaut AI: OFF")
        return ""   -- hide the command from chat
    end)

    -- health ------------------------------------------------------------------
    local lastHit, lastDmg = 0, 0
    hook.add("EntityTakeDamage", "jugg_hp", function(target, attacker, inflictor, amount)
        if J.dead or (target ~= boxes[1] and target ~= boxes[2]) then return end
        if inflictor == turret then return end
        -- one explosion can hit both boxes: count it once
        local now = timer.curtime()
        if now == lastHit and amount == lastDmg then return end
        lastHit, lastDmg = now, amount
        J.hp = J.hp - amount
        if J.hp <= 0 then
            J.hp = 0
            J.dead = true
            setFire(false)
            timer.simple(RESPAWN_TIME, function()
                J.pos, J.hp, J.dead, J.vz, J.ground = spawnPos, MAX_HP, false, 0, true
            end)
        end
    end)

    -- control -----------------------------------------------------------------
    net.receive("jugg_control", function(_, ply)
        if ply ~= owner() then return end
        controller = net.readBool() and ply or nil
        J.keys = 0
        setFire(false)
    end)
    net.receive("jugg_keys", function(_, ply)
        if ply == controller then J.keys = net.readUInt(8) end
    end)

    -- main loop ---------------------------------------------------------------
    local last, nextSend = timer.curtime(), 0
    hook.add("tick", "jugg_main", function()
        local now = timer.curtime()
        local dt = math.min(now - last, 0.1)
        last = now
        if not boxes[1] or not isValid(boxes[1]) then return end

        if not J.dead then
            J.hp = math.min(J.hp + REGEN * dt, MAX_HP)
            if controller and isValid(controller) then controlled(dt) else ai(dt) end
            local top = J.crouch > 0.5 and 34 or 54
            boxes[1]:setPos(J.pos + Vector(0, 0, 18))
            boxes[2]:setPos(J.pos + Vector(0, 0, top))
        end

        if now >= nextSend then
            nextSend = now + 0.05
            net.start("jugg_state")
            net.writeVector(J.pos)
            net.writeFloat(J.yaw)
            net.writeFloat(J.pitch)
            net.writeFloat(J.crouch)
            net.writeUInt(math.floor(J.hp), 24)
            net.writeBool(J.firing)
            net.writeBool(J.ground)
            net.writeBool(J.dead)
            net.send(nil, true)
        end
    end)
end

if CLIENT then
    ---------------------------------------------------------------------------
    -- CLIENT: model, textures, animation, camera, HUD, controls
    ---------------------------------------------------------------------------
    local S = nil                      -- state from server
    local V = { pos = Vector(), yaw = 0, pitch = 0, crouch = 0, walk = 0, phase = 0,
                air = 0, spin = 0, roll = 0, fall = 0 }
    local holos = {}
    local controlling = false

    net.receive("jugg_state", function()
        local first = S == nil
        S = {
            pos = net.readVector(), yaw = net.readFloat(), pitch = net.readFloat(),
            crouch = net.readFloat(), hp = net.readUInt(24), firing = net.readBool(),
            ground = net.readBool(), dead = net.readBool()
        }
        if first then V.pos = S.pos V.yaw = S.yaw end
    end)

    -- loading -----------------------------------------------------------------
    local function load()
        local mats = {}
        for name, url in pairs(TEXTURE_URLS) do
            local m = material.create("VertexLitGeneric")
            if url ~= "" then
                m:setTextureURL("$basetexture", url)
            else
                print("Juggernaut: no link for texture " .. name)
            end
            mats[name] = m
        end

        local queue = {}
        local function fetch(file, url)
            if url == "" then print("Juggernaut: no link for " .. file) return end
            http.get(url, function(body, _, _, code)
                if code ~= 200 then print("Juggernaut: cannot download " .. file .. " (" .. code .. ")") return end
                queue[#queue + 1] = body
            end, function(err) print("Juggernaut: " .. file .. " " .. err) end)
        end
        fetch("juggernaut.obj", JUGGERNAUT_OBJ)
        fetch("minigun.obj", MINIGUN_OBJ)

        local job = nil
        hook.add("think", "jugg_load", function()
            if not job then
                local body = table.remove(queue, 1)
                if not body then return end
                job = coroutine.wrap(function()
                    local meshes = mesh.createFromObj(body, true)
                    for name, m in pairs(meshes) do
                        local part, tex = string.match(name, "^(%a+)_(%a+)$")
                        local h = holograms.create(chip():getPos(), Angle(), "models/holograms/cube.mdl")
                        h:setMesh(m)
                        h:setMeshMaterial(mats[tex])
                        h:setRenderBounds(Vector(-80, -80, -80), Vector(80, 80, 80))
                        holos[#holos + 1] = { h = h, part = part }
                        coroutine.yield()
                    end
                    return true
                end)
            end
            while cpuAverage() < cpuMax() * 0.4 do
                if job() then job = nil break end
            end
        end)
    end

    local perms = { "http.get", "material.urlcreate", "mesh" }
    local allowed = player() == owner()
    if not allowed then
        allowed = hasPermission("http.get", JUGGERNAUT_OBJ) and hasPermission("mesh")
            and hasPermission("material.urlcreate", TEXTURE_URLS.camo)
    end
    if allowed then
        load()
    else
        setupPermissionRequest(perms, "Download the Juggernaut model and textures", true)
        hook.add("permissionrequest", "jugg_perm", function()
            if permissionRequestSatisfied() then load() end
        end)
    end

    -- animation ---------------------------------------------------------------
    local function zRot(pitch, v)   -- height of v after pitching it
        local r = math.rad(pitch)
        return -math.sin(r) * v[1] + math.cos(r) * v[3]
    end

    local THIGH = { L = Vector(0, 4, 36),     R = Vector(0, -4, 36) }
    local SHIN  = { L = Vector(0.3, 0.6, -16), R = Vector(0.3, -0.6, -16) }
    local FOOT  = { L = Vector(-0.8, 0.2, -15), R = Vector(-0.8, -0.2, -15) }

    local function animate()
        if not S then return end
        local dt = math.min(timer.frametime(), 0.1)
        local f = math.min(dt * 14, 1)

        local old = V.pos
        V.pos = old + (S.pos - old) * f
        if old:getDistance(S.pos) > 300 then V.pos = S.pos end
        V.yaw = V.yaw + math.normalizeAngle(S.yaw - V.yaw) * f
        V.pitch = V.pitch + (S.pitch - V.pitch) * f
        V.crouch = V.crouch + (S.crouch - V.crouch) * f
        V.air = approach(V.air, S.ground and 0 or 1, dt * 6)
        V.fall = approach(V.fall, S.dead and 1 or 0, dt * 2)

        -- walking: legs move according to the real speed
        local moved = V.pos - old
        local dist = moved:getLength2D()
        local speed = dt > 0 and dist / dt or 0
        V.walk = approach(V.walk, (speed > 8 and S.ground) and 1 or 0, dt * 5)
        if dist > 0 then
            local fwd = Angle(0, V.yaw, 0):getForward()
            local dir = moved:dot(fwd) < -0.3 * dist and -1 or 1
            V.phase = V.phase + dir * dist / 58 * math.pi * 2
        end

        -- minigun barrels
        V.spin = approach(V.spin, S.firing and 1800 or 0, dt * (S.firing and 1500 or 700))   -- slow spin-up / spin-down
        V.roll = (V.roll + V.spin * dt) % 360

        local c = V.crouch
        local legs, low = {}, 1000
        for side, offset in pairs({ L = 0, R = math.pi }) do
            local ph = V.phase + offset
            local thigh = -65 * c - 28 * V.walk * (1 - 0.4 * c) * math.sin(ph)
            local knee = 120 * c + 45 * V.walk * (1 - 0.5 * c) * math.max(0, math.cos(ph))
            thigh = thigh + ((side == "L" and -40 or -12) - thigh) * V.air
            knee = knee + ((side == "L" and 75 or 50) - knee) * V.air
            legs[side] = { thigh, knee }
            low = math.min(low, 36 + zRot(thigh, SHIN[side]) + zRot(thigh + knee, FOOT[side]))
        end
        local dz = (5 - low) * (1 - V.air)   -- keep the lowest foot on the floor

        local root = V.pos
        local rootAng = Angle(0, V.yaw, 0)
        if V.fall > 0 then rootAng = Angle(-85 * V.fall, V.yaw, 0) end   -- death: fall back

        local T = {}
        local function place(name, parent, lpos, lang)
            local p, a = localToWorld(lpos, lang, parent[1], parent[2])
            T[name] = { p, a }
        end
        local base = { root, rootAng }
        local breathe = math.sin(timer.curtime() * 2) * 0.8
        place("torso", base, Vector(0, 0, 36 + dz), Angle(V.pitch + 8 * c + breathe, 0, 0))
        place("head", T.torso, Vector(0, 0, 26.5), Angle())
        local shake = S.firing and Vector(math.rand(-0.4, 0.4), 0, math.rand(-0.25, 0.25)) or Vector()
        -- arms + gun hang lowered at rest and rise to the normal pose as the barrels spin up
        local droop = DROOP_ANGLE * (1 - math.clamp(V.spin / 1800, 0, 1))
        place("arms", T.torso, Vector(-1, 0, 19), Angle(droop, 0, 0))
        place("gun", T.arms, Vector(0, -8, -14) + shake, Angle())
        place("barrel", T.gun, Vector(), Angle(0, 0, V.roll))
        for side, a in pairs(legs) do
            place("thigh" .. side, base, THIGH[side] + Vector(0, 0, dz), Angle(a[1], 0, 0))
            place("shin" .. side, T["thigh" .. side], SHIN[side], Angle(a[2], 0, 0))
            local footPos = localToWorld(FOOT[side], Angle(), T["shin" .. side][1], T["shin" .. side][2])
            T["foot" .. side] = { footPos, V.air > 0.5 and T["shin" .. side][2] or rootAng }
        end

        for _, o in ipairs(holos) do
            local t = T[o.part]
            if t and isValid(o.h) then
                o.h:setPos(t[1])
                o.h:setAngles(t[2])
            end
        end
    end
    hook.add("think", "jugg_anim", animate)

    -- controls (only the owner of the chip) -------------------------------------
    if player() ~= owner() then return end

    local lastKeys = -1

    local function setControl(on)
        if on == controlling then return end
        if on then
            if not input.canLockControls() then
                print("Juggernaut: wait a few seconds (Starfall lock cooldown / HUD not connected)")
                return
            end
            -- hold the gravity gun so your own weapon does not shoot
            local w = player():getWeapon("weapon_physcannon")
            if isValid(w) then input.selectWeapon(w) end
            input.lockControls(true)
        elseif input.isControlLocked() then
            input.lockControls(false)
        end
        controlling = on
        lastKeys = -1
        net.start("jugg_control")
        net.writeBool(on)
        net.send()
    end

    hook.add("inputPressed", "jugg_toggle", function(key)
        if key ~= KEY.H then return end
        if input.getCursorVisible() and not controlling then return end
        setControl(not controlling)
    end)

    local KEYS = {
        { KEY.W, K_W }, { KEY.S, K_S }, { KEY.A, K_A }, { KEY.D, K_D },
        { KEY.SPACE, K_JUMP }, { KEY.LCONTROL, K_CROUCH }, { KEY.SHIFT, K_RUN }
    }

    hook.add("think", "jugg_input", function()
        if not controlling then return end
        if not input.isControlLocked() then setControl(false) return end   -- ALT pressed
        local k = 0
        if not input.getCursorVisible() then
            for _, v in ipairs(KEYS) do
                if input.isKeyDown(v[1]) then k = bit.bor(k, v[2]) end
            end
            if input.isMouseDown(MOUSE.LEFT) then k = bit.bor(k, K_FIRE) end
        end
        if k ~= lastKeys then
            lastKeys = k
            net.start("jugg_keys")
            net.writeUInt(k, 8)
            net.send()
        end
    end)

    hook.add("calcview", "jugg_cam", function(_, ang)
        if not controlling or not S then return end
        return { origin = cameraPos(V.pos, ang, V.crouch), angles = ang, fov = 90, drawviewer = true }
    end)

    hook.add("drawhud", "jugg_hud", function()
        if not S then return end
        local w, h = render.getGameResolution()
        if not controlling then
            render.setColor(Color(255, 255, 255))
            render.drawSimpleText(w / 2, h - 60, "Press H to control the Juggernaut", 1, 1)
            return
        end
        local bw = 420
        local x, y = w / 2 - bw / 2, h - 80
        render.setColor(Color(0, 0, 0, 180))
        render.drawRect(x - 3, y - 3, bw + 6, 26)
        render.setColor(Color(230, 180, 60))
        render.drawRect(x, y, bw * S.hp / MAX_HP, 20)
        render.setColor(Color(255, 255, 255))
        render.drawSimpleText(w / 2, y + 10, S.dead and "DOWN - respawning" or ("HP " .. S.hp), 1, 1)
        render.drawRect(w / 2 - 8, h / 2 - 1, 16, 2)
        render.drawRect(w / 2 - 1, h / 2 - 8, 2, 16)
    end)
end
