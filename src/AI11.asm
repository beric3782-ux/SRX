// AI11.asm
if !{defined __AI11__} {
define __AI11__()
print "included AI11.asm\n"

// @ Description
// CPU level 11. A level 11 CPU is stored on the fighter as level 10, so every existing
// level 10 behaviour applies unchanged, and a per port flag enables the extras below:
//  - reactive shield / spot dodge against a nearby attack
//  - directed DI instead of level 10's random DI
//  - per move preference weights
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
    db 0, 0, 0, 0                       // frames left in the current shield/dodge
    guard_type:
    db 0, 0, 0, 0                       // 0 = shield, 1 = spot dodge
    last_threat:
    dw 0, 0, 0, 0                       // last opponent action we already reacted to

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

        li      t0, flags
        lbu     t1, 0x000D(v0)          // t1 = port
        andi    t1, t1, 0x0003
        addu    t0, t0, t1              // t0 = address of port's flag
        lli     t1, LEVEL
        bne     t2, t1, _store          // if not level 11...
        sb      r0, 0x0000(t0)          // ...clear flag (delay slot, always runs)
        lli     t1, OS.TRUE
        sb      t1, 0x0000(t0)          // set flag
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
    // Reactive shield / spot dodge. Called once per frame for each CPU.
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

        jal     Global.get_random_int_  // v0 = 0-255
        lli     a0, 256
        OS.read_byte(params + PARAM.DODGE_CHANCE, t0)
        sltu    t0, v0, t0              // t0 = 1 if spot dodge
        li      t1, guard_type
        addu    t1, t1, s1
        sb      t0, 0x0000(t1)
        OS.read_byte(params + PARAM.GUARD_FRAMES, t0)
        beqz    t0, _end
        nop
        sb      t0, 0x0000(s2)

        _hold:
        li      t1, guard_type
        addu    t1, t1, s1
        lbu     t1, 0x0000(t1)
        lli     a1, AI.ROUTINE.LV11_GUARD
        bnel    t1, r0, pc() + 8
        lli     a1, AI.ROUTINE.LV11_DODGE
        jal     0x80132758              // execute AI command
        or      a0, s0, r0

        _end:
        lw      ra, 0x0014(sp)
        lw      s1, 0x0018(sp)
        lw      s2, 0x001C(sp)
        jr      ra
        addiu   sp, sp, 0x0030
    }
}

} // __AI11__
