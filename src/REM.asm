// REM.asm
if !{defined __REM__} {
define __REM__()
print "included REM.asm\n"

// @ Description
// CPU level 12, "REM" (Remorseless). Stored on the fighter as level 10 with AI11.flags = 2,
// so it has every level 10 and level 11 behaviour, plus:
//  - evasion: shields or runs away from attacks, grabs and projectiles
//  - taunts after an opponent is KO'd
//  - double speed input scripts on the ground (waits tick twice per frame)
//  - no attack cooldown: normal attacks and aerials end as soon as no hit is left in them,
//    and aerial landing lag is skipped

include "Global.asm"
include "OS.asm"

scope Rem {

    constant FLAG(2)                    // value of AI11.flags for REM
    constant FIGHTER_LIST(0x800466FC)   // gGCCommonLinks[3], fighter objects
    constant WEAPON_LIST(0x80046704)    // gGCCommonLinks[5], projectile objects
    constant WAIT_SET_STATUS(0x8013E1C8)
    constant FALL_SET_STATUS(0x8013F9E0)

    // feature switches (the test scripts turn them off one at a time). ROLL and DRIFT are
    // written but off: in test matches they got REM hit more than shielding did.
    constant EVADE(1)
    constant TAUNT(2)
    constant SPEED(4)
    constant CANCEL(8)
    constant RUN(16)                    // run out of range
    constant ROLL(32)
    constant SHIELD(64)
    constant DRIFT(128)                 // air drift away
    options:
    db EVADE | TAUNT | SPEED | CANCEL | RUN | SHIELD
    OS.align(4)
    evade_range:
    float32 500                         // only dodge threats this close

    // per port state
    busy:
    db 0, 0, 0, 0                       // 1 if REM issued the command this frame
    hold:
    db 0, 0, 0, 0                       // frames to leave the current command alone
    guarding:
    db 0, 0, 0, 0                       // 1 while holding shield
    taunt_pending:
    db 0, 0, 0, 0
    dead_seen:
    db 0, 0, 0, 0                       // bit per opponent port already counted as KO'd
    seen_hit:
    db 0, 0, 0, 0                       // the current attack has had an active hitbox
    cancel_action:
    dw 0, 0, 0, 0
    cancel_frames:
    dw 0, 0, 0, 0
    stats:
    dw 0, 0, 0, 0                       // rolls, jumps and run aways started
    dw 0, 0, 0, 0                       // frames spent shielding
    dw 0, 0, 0, 0                       // attacks cut short
    dw 0, 0, 0, 0                       // taunts
    dw 0, 0, 0, 0                       // extra input ticks
    dw 0, 0, 0, 0                       // rolls
    dw 0, 0, 0, 0                       // run aways
    dw 0, 0, 0, 0                       // jumps

    // @ Description
    // Adds 1 to a counter. Uses t8 and t9.
    macro count(row) {
        li      t8, Rem.stats + ({row} * 0x10)
        sll     t9, s1, 2
        addu    t8, t8, t9
        lw      t9, 0x0000(t8)
        addiu   t9, t9, 1
        sw      t9, 0x0000(t8)
    }

    // @ Description
    // Branches to target if a feature is switched off. Uses t8.
    macro unless(feature, target) {
        li      t8, Rem.options
        lbu     t8, 0x0000(t8)
        andi    t8, t8, {feature}
        beqz    t8, {target}
        nop
    }

    // @ Description
    // Stores a byte in a per port array. Uses t8.
    macro set_port(array, register) {
        li      t8, {array}
        addu    t8, t8, s1
        sb      {register}, 0x0000(t8)
    }

    // @ Description
    // Runs a CPU input routine for the fighter in s0.
    macro command(routine) {
        lli     a1, {routine}
        jal     0x80132758              // execute AI command
        or      a0, s0, r0
    }

    // @ Description
    // Returns v0 = 1 if a move script may still create a hitbox.
    // a0 = address of the script's command pointer (stack depth is at +0x4)
    scope scan_: {
        lw      t0, 0x0000(a0)          // t0 = next command
        beqz    t0, _no                 // script finished
        nop
        lw      t1, 0x0004(a0)
        bnez    t1, _yes                // inside a loop or subroutine, assume more
        nop
        lli     t2, 0                   // t2 = return address
        lli     t3, 64                  // t3 = commands left to look at

        _loop:
        beqz    t3, _yes                // too long to tell (or an endless loop)
        addiu   t3, t3, -1
        lw      t4, 0x0000(t0)
        srl     t5, t4, 26              // t5 = opcode
        beqz    t5, _no                 // 0 = end of script
        lli     t6, 3
        beq     t5, t6, _yes            // 3, 4 = make hitbox
        lli     t6, 4
        beq     t5, t6, _yes
        lli     t6, 11
        beq     t5, t6, _yes            // 11 = hitbox can hit again
        lli     t6, 34
        bne     t5, t6, _not_subroutine
        lli     t6, 35
        bnez    t2, _yes                // nested subroutine
        nop
        addiu   t2, t0, 0x0008
        b       _loop
        lw      t0, 0x0004(t0)

        _not_subroutine:
        bne     t5, t6, _not_return
        lli     t6, 36
        beqz    t2, _no
        nop
        or      t0, t2, r0
        b       _loop
        lli     t2, 0

        _not_return:
        bne     t5, t6, _not_goto
        nop
        b       _loop
        lw      t0, 0x0004(t0)

        _not_goto:
        sltiu   t6, t5, 52
        bnez    t6, _vanilla_length
        srl     t6, t4, 24              // t6 = first byte of a custom command
        lli     t7, 0x00DB
        beq     t6, t7, _yes            // jumps into another moveset file
        lli     t7, 0x00D6
        beq     t6, t7, _two_words
        lli     t7, 0x00D9
        beq     t6, t7, _two_words
        lli     t7, 0x00DC
        beq     t6, t7, _two_words
        nop
        b       _loop
        addiu   t0, t0, 0x0004

        _vanilla_length:
        lli     t6, 7
        beq     t5, t6, _two_words
        lli     t6, 12
        beq     t5, t6, _two_words
        lli     t6, 13
        beq     t5, t6, _two_words
        lli     t6, 46
        beq     t5, t6, _two_words
        lli     t6, 31
        beq     t5, t6, _four_words
        lli     t6, 38
        beq     t5, t6, _four_words
        lli     t6, 39
        beq     t5, t6, _four_words
        nop
        b       _loop
        addiu   t0, t0, 0x0004

        _two_words:
        b       _loop
        addiu   t0, t0, 0x0008

        _four_words:
        b       _loop
        addiu   t0, t0, 0x0010

        _no:
        jr      ra
        lli     v0, 0

        _yes:
        jr      ra
        lli     v0, 1
    }

    // @ Description
    // Returns v0 = 1 if a fighter has a hitbox out or one still to come.
    // a0 = fighter struct
    scope attack_pending_: {
        lw      t0, 0x0294(a0)          // any hitbox active?
        lw      t1, 0x0358(a0)
        or      t0, t0, t1
        lw      t1, 0x041C(a0)
        or      t0, t0, t1
        lw      t1, 0x04E0(a0)
        or      t0, t0, t1
        beqz    t0, _check_scripts
        nop
        jr      ra
        lli     v0, 1

        _check_scripts:
        addiu   sp, sp,-0x0020
        sw      ra, 0x0014(sp)
        sw      a0, 0x0018(sp)
        jal     scan_
        addiu   a0, a0, 0x086C          // main script
        bnez    v0, _end
        nop
        lw      a0, 0x0018(sp)
        jal     scan_
        addiu   a0, a0, 0x088C          // second script
        _end:
        lw      ra, 0x0014(sp)
        jr      ra
        addiu   sp, sp, 0x0020
    }

    // @ Description
    // Looks for something to get away from.
    // s0 = fighter struct
    // @ Returns
    // v0 - 0 nothing, 1 attack, 2 grab, 3 projectile
    // f0 - x position of the threat
    scope find_threat_: {
        addiu   sp, sp,-0x0030
        sw      ra, 0x0014(sp)
        sw      s4, 0x0018(sp)
        sw      s5, 0x001C(sp)

        li      s4, FIGHTER_LIST
        lw      s4, 0x0000(s4)          // s4 = first fighter object

        _fighter_loop:
        beqz    s4, _projectiles
        nop
        lw      s5, 0x0084(s4)          // s5 = fighter struct
        beq     s5, s0, _next_fighter
        nop
        lbu     t0, 0x000C(s5)
        lbu     t1, 0x000C(s0)
        beq     t0, t1, _next_fighter   // team mate
        nop
        lw      t0, 0x0024(s5)          // t0 = their action
        lli     t1, Action.Grab
        beq     t0, t1, _grab
        sltiu   t1, t0, Action.Jab1     // attacks and specials are Jab1 and above
        bnez    t1, _next_fighter
        addiu   t1, t0, -Action.LandingAirN
        sltiu   t1, t1, Action.LandingAirX - Action.LandingAirN + 1
        bnez    t1, _next_fighter
        nop
        jal     attack_pending_
        or      a0, s5, r0
        beqz    v0, _next_fighter
        nop
        b       _distance
        lli     t7, 1                   // t7 = type attack

        _grab:
        lw      t0, 0x001C(s5)          // frames into the grab
        sltiu   t0, t0, 16
        beqz    t0, _next_fighter       // missed
        nop
        lli     t7, 2                   // t7 = type grab

        _distance:
        lw      t0, 0x0078(s0)          // my position
        lw      t1, 0x0078(s5)          // their position
        lwc1    f4, 0x0000(t0)
        lwc1    f0, 0x0000(t1)
        sub.s   f4, f4, f0              // from them to me
        lw      t2, 0x0044(s5)          // their facing direction
        mtc1    t2, f6
        cvt.s.w f6, f6
        mul.s   f6, f6, f4              // negative if I'm behind them
        abs.s   f4, f4                  // x distance
        mtc1    r0, f8
        c.lt.s  f6, f8
        nop
        bc1f    _facing_me
        nop
        lui     t2, 0x4396              // 300.0
        mtc1    t2, f6
        c.le.s  f4, f6
        nop
        bc1f    _next_fighter
        nop
        _facing_me:
        li      t2, evade_range
        lwc1    f6, 0x0000(t2)
        c.le.s  f4, f6
        nop
        bc1f    _next_fighter
        nop
        lwc1    f4, 0x0004(t0)
        lwc1    f6, 0x0004(t1)
        sub.s   f4, f4, f6
        abs.s   f4, f4                  // y distance
        lui     t2, 0x4416              // 600.0
        mtc1    t2, f6
        c.le.s  f4, f6
        nop
        bc1f    _next_fighter
        nop
        b       _end
        or      v0, t7, r0

        _next_fighter:
        b       _fighter_loop
        lw      s4, 0x0004(s4)

        _projectiles:
        li      s4, WEAPON_LIST
        lw      s4, 0x0000(s4)

        _weapon_loop:
        beqz    s4, _none
        nop
        lw      s5, 0x0084(s4)          // s5 = projectile struct
        beqz    s5, _next_weapon
        nop
        lbu     t0, 0x0010(s5)          // projectile team
        lbu     t1, 0x000C(s0)
        beq     t0, t1, _next_weapon
        nop
        lw      t0, 0x0074(s4)          // t0 = position object
        beqz    t0, _next_weapon
        nop
        lw      t1, 0x0078(s0)
        lwc1    f4, 0x0000(t1)          // my x
        lwc1    f0, 0x001C(t0)          // its x
        sub.s   f8, f4, f0              // f8 = from it to me
        abs.s   f4, f8
        lui     t2, 0x442F              // 700.0
        mtc1    t2, f6
        c.le.s  f4, f6
        nop
        bc1f    _next_weapon
        nop
        lwc1    f4, 0x0004(t1)
        lwc1    f6, 0x0020(t0)
        sub.s   f4, f4, f6
        abs.s   f4, f4
        lui     t2, 0x43FA              // 500.0
        mtc1    t2, f6
        c.le.s  f4, f6
        nop
        bc1f    _next_weapon
        nop
        lwc1    f6, 0x0020(s5)          // its x speed
        mul.s   f6, f6, f8
        mtc1    r0, f10
        c.lt.s  f10, f6                 // moving toward me?
        nop
        bc1t    _end
        lli     v0, 3

        _next_weapon:
        b       _weapon_loop
        lw      s4, 0x0004(s4)

        _none:
        lli     v0, 0

        _end:
        lw      ra, 0x0014(sp)
        lw      s4, 0x0018(sp)
        lw      s5, 0x001C(sp)
        jr      ra
        addiu   sp, sp, 0x0030
    }

    // @ Description
    // Replaces ftComputerProcessAll's call to ftComputerUpdateInputs, which every CPU reaches
    // every frame. (The level 11 hook in AI.asm only runs when an input script has finished.)
    // REM acts here so that it reacts on any frame and has the last word on this frame's inputs.
    // s0 = fighter struct
    scope every_frame_: {
        OS.patch_start(0xB52CC, 0x8013A88C)
        jal     every_frame_
        or      a0, s0, r0
        OS.patch_end()

        addiu   sp, sp,-0x0018
        sw      ra, 0x0014(sp)
        jal     update_
        nop
        jal     0x80131C68              // original: ftComputerUpdateInputs(fp)
        or      a0, s0, r0
        lw      ra, 0x0014(sp)
        jr      ra
        addiu   sp, sp, 0x0018
    }

    // @ Description
    // Everything REM does beyond level 11.
    // s0 = fighter struct
    scope update_: {
        addiu   sp, sp,-0x0060
        sw      ra, 0x0014(sp)
        sw      s1, 0x0018(sp)
        sw      s2, 0x001C(sp)
        sw      s3, 0x0020(sp)
        // 0x0024 = threat type, 0x0028 = threat x, 0x002C = away (1 = right)
        // 0x0030 = room behind, 0x0034 = room past the threat, 0x0040 = ledge vec3

        lbu     s1, 0x000D(s0)
        andi    s1, s1, 0x0003          // s1 = port
        li      t0, AI11.flags
        addu    t0, t0, s1
        lbu     t0, 0x0000(t0)
        lli     t1, FLAG
        bne     t0, t1, _end            // not REM
        nop
        set_port(busy, r0)

        lw      t0, 0x0024(s0)          // t0 = my action
        sltiu   t0, t0, 5               // KO'd
        beqz    t0, _watch_kos
        nop
        set_port(taunt_pending, r0)
        set_port(guarding, r0)
        set_port(hold, r0)
        b       _end
        nop

        // ---- note opponents being KO'd ----
        _watch_kos:
        li      t0, dead_seen
        addu    t0, t0, s1
        lbu     s2, 0x0000(t0)          // s2 = opponents already counted
        li      t1, FIGHTER_LIST
        lw      t1, 0x0000(t1)
        _ko_loop:
        beqz    t1, _ko_done
        nop
        lw      t2, 0x0084(t1)          // t2 = fighter struct
        beq     t2, s0, _ko_next
        nop
        lbu     t3, 0x000C(t2)
        lbu     t4, 0x000C(s0)
        beq     t3, t4, _ko_next        // team mate
        nop
        lbu     t3, 0x000D(t2)
        lli     t4, 1
        sllv    t4, t4, t3              // t4 = their bit
        lw      t3, 0x0024(t2)
        sltiu   t3, t3, 5
        beqz    t3, _alive
        nop
        and     t3, s2, t4
        bnez    t3, _ko_next            // already counted
        or      s2, s2, t4
        lli     t3, 1
        set_port(taunt_pending, t3)
        b       _ko_next
        nop
        _alive:
        nor     t4, t4, r0
        and     s2, s2, t4
        _ko_next:
        b       _ko_loop
        lw      t1, 0x0004(t1)
        _ko_done:
        set_port(dead_seen, s2)

        // ---- no attack cooldown ----
        unless(Rem.CANCEL, _evade)
        lw      s2, 0x0024(s0)          // s2 = action
        addiu   t0, s2, -Action.LandingAirN
        sltiu   t0, t0, Action.LandingAirX - Action.LandingAirN + 1
        bnez    t0, _cancel             // skip landing lag
        nop
        addiu   t0, s2, -Action.Jab1
        sltiu   t0, t0, Action.DSmash - Action.Jab1 + 1
        bnez    t0, _attacking
        addiu   t0, s2, -Action.AttackAirN
        sltiu   t0, t0, Action.AttackAirD - Action.AttackAirN + 1
        bnez    t0, _attacking
        nop
        li      t0, cancel_action
        sll     t1, s1, 2
        addu    t0, t0, t1
        sw      r0, 0x0000(t0)
        b       _evade
        nop

        _attacking:
        sll     t1, s1, 2
        li      t0, cancel_action
        addu    t0, t0, t1
        lw      t2, 0x0000(t0)          // t2 = attack being tracked
        li      t3, cancel_frames
        addu    t3, t3, t1
        lw      t4, 0x0000(t3)          // t4 = its frame count last time
        lw      t5, 0x001C(s0)          // t5 = frames into the action
        sw      t5, 0x0000(t3)
        sw      s2, 0x0000(t0)
        bne     t2, s2, _new_attack
        sltu    t6, t5, t4
        beqz    t6, _check_hits
        nop
        _new_attack:
        set_port(seen_hit, r0)
        _check_hits:
        lw      t0, 0x0294(s0)
        lw      t1, 0x0358(s0)
        or      t0, t0, t1
        lw      t1, 0x041C(s0)
        or      t0, t0, t1
        lw      t1, 0x04E0(s0)
        or      t0, t0, t1
        beqz    t0, _no_hitbox
        nop
        lli     t0, 1
        set_port(seen_hit, t0)
        b       _evade
        nop
        _no_hitbox:
        li      t0, seen_hit
        addu    t0, t0, s1
        lbu     t0, 0x0000(t0)
        beqz    t0, _evade              // still winding up
        nop
        lw      t0, 0x0040(s0)          // hitlag
        bnez    t0, _evade
        nop
        jal     attack_pending_
        or      a0, s0, r0
        bnez    v0, _evade              // another hit is coming
        nop

        _cancel:
        lw      t0, 0x014C(s0)          // 0 = grounded
        bnez    t0, _cancel_air
        lw      a0, 0x0004(s0)          // a0 = fighter object
        jal     WAIT_SET_STATUS
        nop
        b       _cancel_done
        nop
        _cancel_air:
        jal     FALL_SET_STATUS
        nop
        _cancel_done:
        set_port(seen_hit, r0)
        set_port(hold, r0)
        set_port(guarding, r0)
        li      t0, cancel_action
        sll     t1, s1, 2
        addu    t0, t0, t1
        sw      r0, 0x0000(t0)
        count(2)
        command(AI.ROUTINE.NULL)        // drop whatever was still being pressed
        lli     t0, 1
        set_port(busy, t0)
        b       _end
        nop

        // ---- evasion ----
        _evade:
        li      t0, hold
        addu    t0, t0, s1
        lbu     t1, 0x0000(t0)
        beqz    t1, _look
        addiu   t1, t1, -1
        sb      t1, 0x0000(t0)          // let the current roll / jump play out
        lli     t0, 1
        set_port(busy, t0)
        b       _end
        nop

        _look:
        unless(Rem.EVADE, _safe)
        jal     find_threat_
        nop
        sw      v0, 0x0024(sp)
        beqz    v0, _safe
        swc1    f0, 0x0028(sp)

        lw      t0, 0x0078(s0)
        lwc1    f4, 0x0000(t0)          // my x
        sub.s   f6, f4, f0
        mtc1    r0, f8
        c.le.s  f8, f6                  // 1 = I'm on the right of it
        lli     t0, 1
        bc1t    _away_set
        nop
        lli     t0, 0
        _away_set:
        sw      t0, 0x002C(sp)

        lw      t0, 0x014C(s0)
        beqz    t0, _ground
        nop

        // airborne over the stage: drift away
        unless(Rem.DRIFT, _end)
        lw      t0, 0x00EC(s0)          // floor line below, -1 offstage
        bltz    t0, _end
        nop
        lw      t0, 0x002C(sp)
        lli     a1, AI.ROUTINE.STICK_LEFT
        beqz    t0, pc() + 12
        nop
        lli     a1, AI.ROUTINE.STICK_RIGHT
        jal     0x80132758              // execute AI command
        or      a0, s0, r0
        lli     t0, 1
        set_port(busy, t0)
        b       _end
        nop

        _ground:
        lw      t0, 0x0024(s0)          // can I act?
        addiu   t1, t0, -Action.Idle
        sltiu   t1, t1, Action.RunBrake - Action.Idle + 1
        bnez    t1, _room
        addiu   t1, t0, -Action.Turn
        sltiu   t1, t1, 2               // turn, turn run
        bnez    t1, _room
        addiu   t1, t0, -Action.Crouch
        sltiu   t1, t1, Action.CrouchEnd - Action.Crouch + 1
        bnez    t1, _room
        addiu   t1, t0, -Action.ShieldOn
        sltiu   t1, t1, Action.ShieldStun - Action.ShieldOn + 1
        bnez    t1, _room
        nop
        b       _end                    // busy
        nop

        _room:
        lw      a0, 0x00EC(s0)          // my floor line
        bltz    a0, _end
        nop
        jal     0x800F4428              // left edge of the floor
        addiu   a1, sp, 0x0040
        lw      t0, 0x0078(s0)
        lwc1    f4, 0x0000(t0)
        lwc1    f6, 0x0040(sp)
        sub.s   f4, f4, f6              // room to the left
        swc1    f4, 0x0030(sp)
        lw      a0, 0x00EC(s0)
        jal     0x800F4448              // right edge of the floor
        addiu   a1, sp, 0x0040
        lw      t0, 0x0078(s0)
        lwc1    f4, 0x0000(t0)
        lwc1    f6, 0x0040(sp)
        sub.s   f6, f6, f4              // room to the right
        lwc1    f4, 0x0030(sp)          // room to the left
        lw      t0, 0x002C(sp)
        beqz    t0, _store_room         // away = left: behind = left room
        nop
        mov.s   f8, f4
        mov.s   f4, f6
        mov.s   f6, f8
        _store_room:
        swc1    f4, 0x0030(sp)          // room behind me
        swc1    f6, 0x0034(sp)          // room past the threat

        lwc1    f6, 0x0028(sp)          // threat x
        lw      t0, 0x0078(s0)
        lwc1    f8, 0x0000(t0)
        sub.s   f10, f8, f6
        abs.s   f10, f10                // f10 = distance to threat

        lw      t0, 0x0024(sp)          // t0 = type
        lli     t1, 3
        beq     t0, t1, _shield         // projectile
        lli     t1, 2
        bne     t0, t1, _strike
        nop

        // grab: shields don't help, so roll or jump
        unless(Rem.ROLL, _jump)
        lui     t1, 0x43FA              // 500.0
        mtc1    t1, f6
        lwc1    f4, 0x0030(sp)
        c.le.s  f6, f4
        nop
        bc1t    _roll_away
        nop
        b       _jump
        nop

        _strike:
        lui     t1, 0x43E1              // 450.0
        mtc1    t1, f6
        c.le.s  f10, f6
        nop
        bc1t    _close
        nop
        lw      t0, 0x0024(s0)
        addiu   t0, t0, -Action.ShieldOn
        sltiu   t0, t0, Action.ShieldStun - Action.ShieldOn + 1
        bnez    t0, _shield             // stay in shield
        nop
        lui     t1, 0x4396              // 300.0
        mtc1    t1, f6
        lwc1    f4, 0x0030(sp)
        c.le.s  f6, f4
        nop
        bc1f    _shield
        nop
        // far enough to just run out of range
        unless(Rem.RUN, _shield)
        lw      t0, 0x002C(sp)
        lli     a1, AI.ROUTINE.STICK_LEFT
        beqz    t0, pc() + 12
        nop
        lli     a1, AI.ROUTINE.STICK_RIGHT
        jal     0x80132758              // execute AI command
        or      a0, s0, r0
        count(6)
        b       _took_action
        nop

        _close:
        lui     t1, 0x4416              // 600.0
        mtc1    t1, f6
        lwc1    f4, 0x0030(sp)
        c.le.s  f6, f4
        nop
        bc1t    _roll_away
        nop
        lui     t1, 0x43AF              // 350.0
        mtc1    t1, f8
        c.le.s  f10, f8
        nop
        bc1f    _shield
        nop
        lwc1    f4, 0x0034(sp)
        c.le.s  f6, f4                  // room to roll past them
        nop
        bc1t    _roll_past
        nop
        b       _shield
        nop

        _roll_past:
        lw      t0, 0x002C(sp)
        b       _roll
        xori    t0, t0, 0x0001

        _roll_away:
        lw      t0, 0x002C(sp)

        _roll:
        lw      t1, 0x0024(s0)
        lli     t2, Action.ShieldStun
        beq     t1, t2, _shield         // can't roll while the shield is being hit
        nop
        unless(Rem.ROLL, _shield)
        lli     a1, AI.ROUTINE.REM_ROLL_LEFT
        beqz    t0, pc() + 12
        nop
        lli     a1, AI.ROUTINE.REM_ROLL_RIGHT
        jal     0x80132758              // execute AI command
        or      a0, s0, r0
        lli     t0, 10
        set_port(hold, t0)
        set_port(guarding, r0)
        count(5)
        b       _took_action
        nop

        _jump:
        command(AI.ROUTINE.SHORT_HOP_AWAY)
        lli     t0, 12
        set_port(hold, t0)
        set_port(guarding, r0)
        count(7)
        b       _took_action
        nop

        _shield:
        unless(Rem.SHIELD, _end)
        lw      t0, 0x0034(s0)          // shield health
        slti    t0, t0, 16
        bnez    t0, _jump               // about to break
        nop
        command(AI.ROUTINE.LV11_GUARD)
        lli     t0, 1
        set_port(guarding, t0)
        count(1)

        _took_action:
        lli     t0, 1
        set_port(busy, t0)
        b       _end
        nop

        // ---- nothing to dodge ----
        _safe:
        li      t0, guarding
        addu    t0, t0, s1
        lbu     t0, 0x0000(t0)
        beqz    t0, _taunt
        nop
        set_port(guarding, r0)
        command(AI.ROUTINE.LV11_GUARD_END)
        b       _took_action
        nop

        _taunt:
        unless(Rem.TAUNT, _no_taunt)
        lw      t0, 0x014C(s0)
        bnez    t0, _end
        nop
        jal     AI11.offense_           // punish / edge guard, every frame for REM
        nop
        li      t0, taunt_pending
        addu    t0, t0, s1
        lbu     t0, 0x0000(t0)
        beqz    t0, _no_taunt
        nop
        lw      t0, 0x0024(s0)
        addiu   t1, t0, -Action.Dash
        sltiu   t1, t1, Action.RunBrake - Action.Dash + 1
        bnez    t1, _stop               // stop first
        addiu   t1, t0, -Action.Idle
        sltiu   t1, t1, Action.Dash - Action.Idle
        beqz    t1, _end
        nop
        set_port(taunt_pending, r0)
        command(AI.ROUTINE.TAUNT)
        lli     t0, 10
        set_port(hold, t0)
        count(3)
        b       _took_action
        nop

        _stop:
        command(AI.ROUTINE.LV11_HOLD)
        b       _took_action
        nop

        // ---- double speed: tick input script waits twice ----
        _no_taunt:
        unless(Rem.SPEED, _end)
        lbu     t0, 0x01CC + 0x07(s0)   // frames until the next input
        sltiu   t1, t0, 2
        bnez    t1, _end                // never skip a 1 frame step
        addiu   t0, t0, -1
        sb      t0, 0x01CC + 0x07(s0)
        count(4)

        _end:
        lw      ra, 0x0014(sp)
        lw      s1, 0x0018(sp)
        lw      s2, 0x001C(sp)
        lw      s3, 0x0020(sp)
        jr      ra
        addiu   sp, sp, 0x0060
    }
}

} // __REM__
