// AI11.asm
if !{defined __AI11__} {
define __AI11__()
print "included AI11.asm\n"

// @ Description
// CPU level 11. A level 11 CPU is stored on the fighter as level 10, so every existing
// level 10 behaviour applies unchanged, and a per port flag enables the extras below:
//  - reactive shield against a nearby attack
//  - directed DI instead of level 10's random DI
//  - per move preference weights
//  - punishing: attacks an opponent who is stuck in recovery, landing lag, etc.
//  - edge guarding: waits at the ledge and hits an opponent coming back to the stage
// The numbers were tuned by playing level 11 against level 10 (see scripts/ai11).

include "Global.asm"
include "OS.asm"

scope AI11 {

    constant LEVEL(11)
    constant NUM_INPUTS(0x60)           // size of each weight table

    // per port state
    flags:
    db 0, 0, 0, 0                       // 1 if the fighter in this port is level 11
    guard_timer:
    db 0, 0, 0, 0                       // frames left in the current shield
    last_threat:
    dw 0, 0, 0, 0                       // last opponent action we already reacted to

    // punish / edge guard state
    punish_last:
    dw 0, 0, 0, 0                       // last vulnerable opponent action we rolled for
    punish_armed:
    db 0, 0, 0, 0
    edge_mode:
    db 0, 0, 0, 0                       // 0 undecided, 1 guarding, 2 declined
    attack_table:
    dw 0, 0, 0, 0                       // this fighter's CPU attack table (set by AI.asm)
    stats:
    dw 0, 0, 0, 0                       // punishes started, per port
    dw 0, 0, 0, 0                       // edge guard attacks, per port
    dw 0, 0, 0, 0                       // frames spent edge guarding, per port
    dw 0, 0, 0, 0                       // frames spent running in to punish, per port

    // CPU inputs to try, best first (0 terminated)
    list_punish:
    db 0x15, 0x19, 0x22, 0x1C, 0x17, 0x05, 0x20, 0x13, 0   // smashes, grab, tilts, jab
    list_run:
    db 0x4A, 0x1C, 0                                       // dash attack, grab
    list_edge:
    db 0x22, 0x15, 0x20, 0x05, 0                           // dsmash, fsmash, dtilt, ftilt
    list_shield:
    db 0x1C, 0                                             // grab
    OS.align(4)

    include "AI11Params.asm"

    // @ Description
    // ftManagerInitFighter stores the CPU level here. Turn 11 into 10 + flag.
    scope set_level_: {
        OS.patch_start(0x53980, 0x800D8180)
        j       set_level_
        nop
        _return:
        OS.patch_end()

        // v0 = fighter struct, t2 = cpu level, t3 = used by original line 2
        addiu   sp, sp,-0x0010
        sw      t0, 0x0004(sp)
        sw      t1, 0x0008(sp)

        lbu     t1, 0x000D(v0)          // t1 = port
        andi    t1, t1, 0x0003
        li      t0, punish_armed        // reset per life state
        addu    t0, t0, t1
        sb      r0, 0x0000(t0)
        sb      r0, 0x0004(t0)          // edge_mode
        li      t0, guard_timer
        addu    t0, t0, t1
        sb      r0, 0x0000(t0)
        li      t0, Rem.busy            // reset REM state (6 per port byte arrays)
        addu    t0, t0, t1
        sb      r0, 0x0000(t0)
        sb      r0, 0x0004(t0)
        sb      r0, 0x0008(t0)
        sb      r0, 0x000C(t0)
        sb      r0, 0x0010(t0)
        sb      r0, 0x0014(t0)

        li      t0, flags
        addu    t0, t0, t1              // t0 = address of port's flag
        sb      r0, 0x0000(t0)          // clear flag
        addiu   t1, t2, -LEVEL
        sltiu   t1, t1, 2               // t1 = 1 if level 11 or 12 (REM)
        beqz    t1, _store
        nop
        addiu   t1, t2, -10
        sb      t1, 0x0000(t0)          // 1 = level 11, 2 = REM
        lli     t2, 10                  // behave as level 10 everywhere else

        _store:
        sb      t2, 0x0013(v0)          // original line 1 - set cpu level
        andi    t6, t3, 0xFF7F          // original line 2

        lw      t0, 0x0004(sp)
        lw      t1, 0x0008(sp)
        j       _return
        addiu   sp, sp, 0x0010
    }

    // @ Description
    // Picks the DI option for a level 11 CPU. Called from the level 10 DI code.
    // a1 = fighter struct
    // v0 = in: random option 0-8 chosen by level 10 logic, out: option to use
    // Options: 0 none, 1-4 smash L/R/U/D, 5-8 slide L/R/U/D
    scope di_option_: {
        addiu   sp, sp,-0x0010
        sw      t0, 0x0004(sp)
        sw      t1, 0x0008(sp)

        li      t0, flags
        lbu     t1, 0x000D(a1)
        andi    t1, t1, 0x0003
        addu    t0, t0, t1
        lbu     t0, 0x0000(t0)
        beqz    t0, _end                // keep level 10 behaviour if not level 11
        nop

        OS.read_byte(params + PARAM.DI_MODE, t0)
        beqz    t0, _end                // mode 0 = same as level 10
        nop
        lli     t1, 7
        beql    t0, t1, _end            // mode 7 = never DI
        lli     v0, 0

        lli     t1, 3
        beql    t0, t1, _end            // mode 3 = smash up
        lli     v0, 3
        lli     t1, 4
        beql    t0, t1, _end            // mode 4 = slide up
        lli     v0, 7

        // modes 1/2 = toward stage centre, 5/6 = away (odd = smash, even = slide)
        lw      t1, 0x0078(a1)          // t1 = position
        lw      t1, 0x0000(t1)          // t1 = x position (sign bit set if left of centre)
        srl     t1, t1, 31              // t1 = 1 if left of centre
        lli     v0, 1                   // v0 = smash left
        bnel    t1, r0, pc() + 8
        lli     v0, 2                   // v0 = smash right
        slti    t1, t0, 5               // t1 = 0 if an "away" mode
        bnez    t1, _strength
        nop
        xori    v0, v0, 0x0003          // swap left (1) and right (2)

        _strength:
        andi    t1, t0, 0x0001          // t1 = 1 if smash
        beqzl   t1, _end
        addiu   v0, v0, 4               // slide

        _end:
        lw      t0, 0x0004(sp)
        lw      t1, 0x0008(sp)
        jr      ra
        addiu   sp, sp, 0x0010
    }

    // @ Description
    // Reactive shield. Called once per frame for each CPU.
    // s0 = fighter struct
    scope defense_: {
        addiu   sp, sp,-0x0030
        sw      ra, 0x0014(sp)
        sw      s1, 0x0018(sp)
        sw      s2, 0x001C(sp)

        lbu     s1, 0x000D(s0)          // s1 = port
        andi    s1, s1, 0x0003
        li      t0, flags
        addu    t0, t0, s1
        lbu     t0, 0x0000(t0)
        beqz    t0, _end                // not level 11
        nop
        lli     t1, Rem.FLAG
        beq     t0, t1, _end            // REM dodges with its own logic
        nop

        li      s2, guard_timer
        addu    s2, s2, s1              // s2 = address of timer

        lw      t0, 0x014C(s0)          // t0 = kinetic state (0 = grounded)
        bnez    t0, _cancel
        nop
        lw      t0, 0x0024(s0)          // t0 = action
        addiu   t1, t0, -Action.DamageHigh1
        sltiu   t1, t1, Action.Tumble - Action.DamageHigh1 + 1
        bnez    t1, _cancel             // we're being hit
        nop

        _check_timer:
        lbu     t0, 0x0000(s2)          // t0 = timer
        beqz    t0, _look_for_threat
        addiu   t0, t0, -1
        sb      t0, 0x0000(s2)
        beqz    t0, _release
        nop
        b       _hold
        nop

        _cancel:
        lbu     t0, 0x0000(s2)
        beqz    t0, _end
        nop
        sb      r0, 0x0000(s2)

        _release:
        or      a0, s0, r0
        jal     0x80132758              // execute AI command
        lli     a1, AI.ROUTINE.LV11_GUARD_END
        b       _end
        nop

        _look_for_threat:
        // only start from a state that can shield
        lw      t0, 0x0024(s0)          // t0 = action
        addiu   t0, t0, -Action.Idle
        sltiu   t0, t0, Action.RunBrake - Action.Idle + 1
        bnez    t0, _check_opponent
        nop
        lw      t0, 0x0024(s0)
        addiu   t0, t0, -Action.Crouch
        sltiu   t0, t0, Action.CrouchEnd - Action.Crouch + 1
        beqz    t0, _end
        nop

        _check_opponent:
        lw      t4, 0x01CC + 0x6C(s0)   // t4 = opponent fighter struct
        beqz    t4, _end
        nop
        li      t5, last_threat
        sll     t0, s1, 2
        addu    t5, t5, t0              // t5 = address of last threat
        lw      t0, 0x0024(t4)          // t0 = opponent action
        sltiu   t1, t0, Action.Jab1     // attacks and specials are Jab1 and above
        bnezl   t1, _end
        sw      r0, 0x0000(t5)          // not attacking: forget last threat
        lw      t1, 0x0000(t5)
        beq     t0, t1, _end            // already decided for this attack
        nop

        lw      t1, 0x0078(s0)          // t1 = my position
        lw      t2, 0x0078(t4)          // t2 = opponent position
        lwc1    f4, 0x0000(t1)
        lwc1    f6, 0x0000(t2)
        sub.s   f4, f4, f6
        abs.s   f4, f4                  // f4 = x distance
        OS.read_byte(params + PARAM.RANGE, t3)
        sll     t3, t3, 3               // range is stored / 8
        mtc1    t3, f6
        cvt.s.w f6, f6
        c.le.s  f4, f6
        nop
        bc1f    _end                    // too far away
        nop
        lwc1    f4, 0x0004(t1)
        lwc1    f6, 0x0004(t2)
        sub.s   f4, f4, f6
        abs.s   f4, f4                  // f4 = y distance
        lui     t3, 0x4416              // t3 = 600.0
        mtc1    t3, f6
        c.le.s  f4, f6
        nop
        bc1f    _end
        nop

        sw      t0, 0x0000(t5)          // remember this attack

        OS.read_byte(params + PARAM.GUARD_CHANCE, t0)
        beqz    t0, _end                // reactions disabled: leave the RNG untouched
        nop

        jal     Global.get_random_int_  // v0 = 0-255
        lli     a0, 256
        OS.read_byte(params + PARAM.GUARD_CHANCE, t0)
        sltu    t0, v0, t0
        beqz    t0, _end
        nop

        OS.read_byte(params + PARAM.GUARD_FRAMES, t0)
        beqz    t0, _end
        nop
        sb      t0, 0x0000(s2)

        _hold:
        lli     a1, AI.ROUTINE.LV11_GUARD
        jal     0x80132758              // execute AI command
        or      a0, s0, r0

        _end:
        lw      ra, 0x0014(sp)
        lw      s1, 0x0018(sp)
        lw      s2, 0x001C(sp)
        jr      ra
        addiu   sp, sp, 0x0030
    }

    // @ Description
    // Punish and edge guard. Called once per frame for each CPU, after defense_.
    // s0 = fighter struct
    scope offense_: {
        addiu   sp, sp,-0x0050
        sw      ra, 0x0014(sp)
        sw      s1, 0x0018(sp)
        sw      s2, 0x001C(sp)
        sw      s3, 0x0020(sp)
        // 0x0024 = mode, 0x0028 = ledge vec3, 0x0034 = side

        lbu     s1, 0x000D(s0)
        andi    s1, s1, 0x0003          // s1 = port
        li      t0, flags
        addu    t0, t0, s1
        lbu     t0, 0x0000(t0)
        beqz    t0, _end                // not level 11
        nop
        li      t0, Rem.busy
        addu    t0, t0, s1
        lbu     t0, 0x0000(t0)
        bnez    t0, _end                // REM is dodging, taunting, etc.
        nop
        lw      t0, 0x014C(s0)
        bnez    t0, _end                // only act from the ground
        nop
        lw      s2, 0x01CC + 0x6C(s0)   // s2 = opponent fighter struct
        beqz    s2, _end
        nop

        // what can we do from our current action?
        lw      t0, 0x0024(s0)          // t0 = action
        addiu   t1, t0, -Action.ShieldOn
        sltiu   t1, t1, Action.ShieldStun - Action.ShieldOn + 1
        bnezl   t1, _mode_set
        lli     t2, 2                   // 2 = shielding
        addiu   t1, t0, -Action.Run
        sltiu   t1, t1, Action.RunBrake - Action.Run + 1
        bnezl   t1, _mode_set
        lli     t2, 1                   // 1 = running
        addiu   t1, t0, -Action.Idle
        sltiu   t1, t1, Action.Dash - Action.Idle + 1
        bnezl   t1, _mode_set
        lli     t2, 0                   // 0 = standing
        lli     t1, Action.Turn
        beql    t0, t1, _mode_set
        lli     t2, 0
        addiu   t1, t0, -Action.Crouch
        sltiu   t1, t1, Action.CrouchEnd - Action.Crouch + 1
        bnezl   t1, _mode_set
        lli     t2, 0
        b       _end                    // busy
        nop

        _mode_set:
        sw      t2, 0x0024(sp)

        // ---- punish ----
        lw      t0, 0x0024(s2)          // t0 = opponent action
        addiu   t1, t0, -Action.ShieldBreak
        sltiu   t1, t1, Action.Stun - Action.ShieldBreak + 1
        bnez    t1, _vulnerable         // shield broken or dizzy
        addiu   t1, t0, -Action.DownBounceD
        sltiu   t1, t1, Action.DownStandU - Action.DownBounceD + 1
        bnez    t1, _vulnerable         // on the floor
        addiu   t1, t0, -Action.LandingAirN
        sltiu   t1, t1, Action.LandingAirX - Action.LandingAirN + 1
        bnez    t1, _vulnerable         // aerial landing lag
        addiu   t1, t0, -Action.FallSpecial
        sltiu   t1, t1, Action.LandingSpecial - Action.FallSpecial + 1
        bnez    t1, _vulnerable         // helpless
        nop

        // rolls, techs, getups, attacks and grabs that are past their hit frames
        addiu   t1, t0, -Action.TechF
        sltiu   t1, t1, Action.Tech - Action.TechF + 1
        bnez    t1, _check_recovery
        addiu   t1, t0, -Action.RollF
        sltiu   t1, t1, Action.RollB - Action.RollF + 1
        bnez    t1, _check_recovery
        nop
        lli     t1, Action.Grab
        beq     t0, t1, _check_recovery
        addiu   t1, t0, -Action.Jab1
        sltiu   t1, t1, Action.AttackAirD - Action.Jab1 + 1
        beqz    t1, _not_vulnerable
        nop

        _check_recovery:
        lw      t1, 0x001C(s2)          // t1 = frames into the action
        OS.read_byte(params + PARAM.PUNISH_FRAME, t2)
        sltu    t1, t1, t2
        bnez    t1, _edge               // too early to call it a miss
        nop
        lw      t1, 0x0294(s2)          // any hitbox still active?
        lw      t2, 0x0358(s2)
        or      t1, t1, t2
        lw      t2, 0x041C(s2)
        or      t1, t1, t2
        lw      t2, 0x04E0(s2)
        or      t1, t1, t2
        bnez    t1, _edge
        nop

        _vulnerable:
        li      s3, punish_last
        sll     t1, s1, 2
        addu    s3, s3, t1
        lw      t1, 0x0000(s3)
        beq     t0, t1, _armed_check    // already rolled for this one
        nop
        sw      t0, 0x0000(s3)
        jal     Global.get_random_int_
        lli     a0, 256
        OS.read_byte(params + PARAM.PUNISH_CHANCE, t0)
        sltu    t0, v0, t0
        li      t1, punish_armed
        addu    t1, t1, s1
        sb      t0, 0x0000(t1)

        _armed_check:
        li      t0, punish_armed
        addu    t0, t0, s1
        lbu     t0, 0x0000(t0)
        beqz    t0, _edge
        nop

        lw      t0, 0x0024(sp)          // t0 = mode
        li      a0, list_punish
        lli     t1, 1
        bne     t0, t1, pc() + 16
        nop
        li      a0, list_run
        lli     t1, 2
        bne     t0, t1, pc() + 16
        nop
        li      a0, list_shield
        jal     find_attack_
        nop
        bltz    v0, _approach           // nothing reaches yet
        nop

        li      t0, punish_armed        // one punish per opening
        addu    t0, t0, s1
        sb      r0, 0x0000(t0)
        li      t0, guard_timer
        addu    t0, t0, s1
        sb      r0, 0x0000(t0)
        li      t0, stats
        sll     t1, s1, 2
        addu    t0, t0, t1
        lw      t1, 0x0000(t0)
        addiu   t1, t1, 1
        sw      t1, 0x0000(t0)
        or      a1, v0, r0
        jal     0x80132758              // execute AI command
        or      a0, s0, r0
        b       _end
        nop

        // run in if the opening is close enough and we share a floor
        _approach:
        lw      t0, 0x0024(sp)
        lli     t1, 2
        beq     t0, t1, _edge           // not out of shield
        nop
        lw      t0, 0x014C(s2)
        bnez    t0, _edge               // opponent is airborne
        nop
        lw      t0, 0x00EC(s0)
        lw      t1, 0x00EC(s2)
        bne     t0, t1, _edge           // different floors
        nop
        OS.read_byte(params + PARAM.PUNISH_APPROACH, t0)
        beqz    t0, _edge
        nop
        sll     t0, t0, 3               // range is stored / 8
        mtc1    t0, f6
        cvt.s.w f6, f6
        lw      t1, 0x0078(s0)
        lwc1    f4, 0x0000(t1)
        lw      t1, 0x0078(s2)
        lwc1    f8, 0x0000(t1)
        sub.s   f4, f8, f4              // f4 = opponent x - my x
        abs.s   f8, f4
        c.le.s  f8, f6
        nop
        bc1f    _edge                   // too far to make it
        nop
        lui     t1, 0x4348              // 200.0
        mtc1    t1, f6
        c.le.s  f8, f6
        nop
        bc1t    _edge                   // already there
        nop
        li      t0, stats + 0x30
        sll     t1, s1, 2
        addu    t0, t0, t1
        lw      t1, 0x0000(t0)
        addiu   t1, t1, 1
        sw      t1, 0x0000(t0)
        mtc1    r0, f10
        c.lt.s  f4, f10                 // 1 = opponent is to our left
        nop
        lli     a1, AI.ROUTINE.STICK_RIGHT
        bc1tl   pc() + 8
        lli     a1, AI.ROUTINE.STICK_LEFT
        jal     0x80132758              // execute AI command
        or      a0, s0, r0
        b       _end
        nop

        _not_vulnerable:
        li      t0, punish_last
        sll     t1, s1, 2
        addu    t0, t0, t1
        sw      r0, 0x0000(t0)

        // ---- edge guard ----
        _edge:
        lw      t0, 0x0024(sp)
        lli     t1, 2
        beq     t0, t1, _end            // not while shielding
        nop
        lw      t0, 0x014C(s2)
        beqz    t0, _edge_off           // opponent is grounded
        lw      t0, 0x0024(s2)
        sltiu   t0, t0, Action.Idle
        bnez    t0, _edge_off           // dead or respawning
        nop
        lw      s3, 0x00EC(s0)          // s3 = floor line we're standing on
        sll     s3, s3, 16
        sra     s3, s3, 16
        bltz    s3, _end
        nop
        jal     Surface.get_clipping_flag_
        or      a0, s3, r0
        andi    v0, v0, 0x4000          // pass-through platforms have no ledge to guard
        bnez    v0, _end
        nop

        or      a0, s3, r0
        jal     0x800F4428              // mpCollisionGetFloorEdgeL(line, vec3*)
        addiu   a1, sp, 0x0028
        lw      t0, 0x0078(s2)
        lwc1    f4, 0x0000(t0)          // f4 = opponent x
        lwc1    f6, 0x0028(sp)          // f6 = left ledge x
        lui     t1, 0x42C8              // 100.0
        mtc1    t1, f8
        sub.s   f10, f6, f8
        c.lt.s  f4, f10
        nop
        bc1tl   _offstage
        addiu   t2, r0, -1              // side = left

        or      a0, s3, r0
        jal     0x800F4448              // mpCollisionGetFloorEdgeR(line, vec3*)
        addiu   a1, sp, 0x0028
        lw      t0, 0x0078(s2)
        lwc1    f4, 0x0000(t0)
        lwc1    f6, 0x0028(sp)
        lui     t1, 0x42C8
        mtc1    t1, f8
        add.s   f10, f6, f8
        c.lt.s  f10, f4
        nop
        bc1tl   _offstage
        lli     t2, 1                   // side = right
        b       _edge_off               // opponent is over the stage
        nop

        _offstage:
        sw      t2, 0x0034(sp)          // side
        lw      t0, 0x0078(s2)
        lwc1    f4, 0x0004(t0)          // opponent y
        lwc1    f6, 0x002C(sp)          // ledge y
        sub.s   f4, f4, f6
        abs.s   f4, f4
        lui     t1, 0x44FA              // 2000.0
        mtc1    t1, f8
        c.lt.s  f4, f8
        nop
        bc1f    _end                    // too far above or below to matter
        nop

        li      s3, edge_mode
        addu    s3, s3, s1
        lbu     t0, 0x0000(s3)
        bnez    t0, _decided
        nop
        jal     Global.get_random_int_
        lli     a0, 256
        OS.read_byte(params + PARAM.EDGE_CHANCE, t0)
        sltu    t0, v0, t0              // 1 = guard
        lli     t1, 2
        subu    t0, t1, t0              // 1 = guard, 2 = declined
        sb      t0, 0x0000(s3)

        _decided:
        lli     t1, 1
        bne     t0, t1, _end
        nop
        li      t0, stats + 0x20
        sll     t1, s1, 2
        addu    t0, t0, t1
        lw      t1, 0x0000(t0)
        addiu   t1, t1, 1
        sw      t1, 0x0000(t0)

        li      a0, list_edge
        jal     find_attack_
        nop
        bltz    v0, _position
        nop
        li      t0, stats + 0x10
        sll     t1, s1, 2
        addu    t0, t0, t1
        lw      t1, 0x0000(t0)
        addiu   t1, t1, 1
        sw      t1, 0x0000(t0)
        or      a1, v0, r0
        jal     0x80132758
        or      a0, s0, r0
        b       _end
        nop

        _position:
        // walk to a spot just inside the ledge and face it
        OS.read_byte(params + PARAM.EDGE_MARGIN, t0)
        beqz    t0, _end                // 0 = only attack, keep level 10 positioning
        nop
        sll     t0, t0, 3
        lw      t1, 0x0034(sp)          // side
        bgezl   t1, pc() + 8
        subu    t0, r0, t0              // t0 = -side * margin
        mtc1    t0, f4
        cvt.s.w f4, f4
        lwc1    f6, 0x0028(sp)
        add.s   f4, f6, f4              // f4 = spot x
        lw      t0, 0x0078(s0)
        lwc1    f6, 0x0000(t0)
        sub.s   f4, f4, f6              // f4 = distance to spot
        abs.s   f8, f4
        mtc1    r0, f10
        c.lt.s  f4, f10                 // 1 = spot is to our left
        nop
        lui     t1, 0x42F0              // 120.0
        mtc1    t1, f6
        c.le.s  f8, f6
        nop
        bc1t    _face
        nop
        mtc1    r0, f10
        c.lt.s  f4, f10
        nop
        lui     t1, 0x442F              // 700.0
        mtc1    t1, f6
        bc1t    _go_left
        nop

        _go_right:
        c.lt.s  f6, f8
        nop
        lli     a1, AI.ROUTINE.LV11_WALK_RIGHT
        bc1tl   _command
        lli     a1, AI.ROUTINE.STICK_RIGHT
        b       _command
        nop

        _go_left:
        c.lt.s  f6, f8
        nop
        lli     a1, AI.ROUTINE.LV11_WALK_LEFT
        bc1tl   _command
        lli     a1, AI.ROUTINE.STICK_LEFT
        b       _command
        nop

        _face:
        lw      t0, 0x0044(s0)          // facing, 1 or -1
        lw      t1, 0x0034(sp)          // side
        beq     t0, t1, _command
        lli     a1, AI.ROUTINE.LV11_HOLD
        lli     a1, AI.ROUTINE.LV11_TURN_RIGHT
        bltzl   t1, _command
        lli     a1, AI.ROUTINE.LV11_TURN_LEFT

        _command:
        jal     0x80132758
        or      a0, s0, r0
        b       _end
        nop

        _edge_off:
        li      t0, edge_mode
        addu    t0, t0, s1
        sb      r0, 0x0000(t0)

        _end:
        lw      ra, 0x0014(sp)
        lw      s1, 0x0018(sp)
        lw      s2, 0x001C(sp)
        lw      s3, 0x0020(sp)
        jr      ra
        addiu   sp, sp, 0x0050
    }

    // @ Description
    // Finds the first input in a priority list whose hitbox will cover the opponent.
    // a0 = list of CPU inputs, s0 = fighter, s1 = port, s2 = opponent
    // v0 = input id, or -1
    scope find_attack_: {
        li      t0, attack_table
        sll     t1, s1, 2
        addu    t0, t0, t1
        lw      t9, 0x0000(t0)          // t9 = attack table
        beqz    t9, _none
        nop
        lw      t8, 0x0078(s0)          // t8 = my position
        lw      t7, 0x0078(s2)          // t7 = opponent position

        _next_input:
        lbu     t0, 0x0000(a0)          // t0 = wanted input
        beqz    t0, _none
        addiu   a0, a0, 1
        or      t1, t9, r0              // t1 = entry

        _next_entry:
        lw      t2, 0x0000(t1)          // t2 = entry input
        addiu   t3, r0, -1
        beq     t2, t3, _next_input     // end of grounded attacks
        nop
        bne     t2, t0, _skip
        nop
        lw      t3, 0x0004(t1)          // t3 = hitbox start frame
        OS.read_byte(params + PARAM.MAX_STARTUP, t4)
        sltu    t4, t4, t3
        bnez    t4, _skip               // too slow
        nop

        // predicted relative position when the hitbox comes out
        OS.read_byte(params + PARAM.PREDICT, t4)
        mult    t3, t4
        mflo    t3
        mtc1    t3, f4
        cvt.s.w f4, f4
        lui     t4, 0x3D80              // 1/16
        mtc1    t4, f6
        mul.s   f4, f4, f6              // f4 = frames to predict
        lwc1    f6, 0x0048(s2)          // opponent x speed
        mul.s   f6, f6, f4
        lwc1    f8, 0x0000(t7)
        add.s   f6, f6, f8
        lwc1    f8, 0x0000(t8)
        sub.s   f6, f6, f8              // f6 = dx
        lwc1    f10, 0x004C(s2)         // opponent y speed
        mul.s   f10, f10, f4
        lwc1    f8, 0x0004(t7)
        add.s   f10, f10, f8
        lwc1    f8, 0x0004(t8)
        sub.s   f10, f10, f8            // f10 = dy

        // smashes and ftilt are aimed with the stick, so either side works
        lli     t3, 0x15
        beq     t0, t3, _abs
        lli     t3, 0x05
        beq     t0, t3, _abs
        lli     t3, 0x22
        beq     t0, t3, _abs
        nop
        lwc1    f8, 0x0044(s0)          // facing (int)
        cvt.s.w f8, f8
        b       _compare
        mul.s   f6, f6, f8
        _abs:
        abs.s   f6, f6

        _compare:
        lwc1    f8, 0x000C(t1)          // min x
        c.le.s  f8, f6
        nop
        bc1f    _skip
        nop
        lwc1    f8, 0x0010(t1)          // max x
        c.le.s  f6, f8
        nop
        bc1f    _skip
        nop
        lwc1    f8, 0x0014(t1)          // min y
        c.le.s  f8, f10
        nop
        bc1f    _skip
        nop
        lwc1    f8, 0x0018(t1)          // max y
        c.le.s  f10, f8
        nop
        bc1f    _skip
        nop
        jr      ra
        or      v0, t0, r0

        _skip:
        b       _next_entry
        addiu   t1, t1, 0x001C

        _none:
        jr      ra
        addiu   v0, r0, -1
    }
}

} // __AI11__
