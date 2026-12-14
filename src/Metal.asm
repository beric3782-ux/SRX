// Metal.asm
// A "metal" skin for every character. It is one more step when changing colour with the
// C buttons: ...last colour -> Metal -> first colour.
//
// It is not a new set of model files. When a fighter wearing it is drawn, each display list of
// its model is copied with the texture, colour and light commands taken out, and a short setup
// list is put in front which draws it with Metal Mario's reflection image instead.

if !{defined __METAL__} {
define __METAL__()

include "os.asm"

scope Metal {
    // RAM for the copied display lists, used as a ring. Four of the most detailed characters need
    // about 0xAC00 bytes a frame, so this holds several frames.
    constant BUFFER_SIZE(0x40000)

    // @ Description
    // Per port: character id + 1 while that port's character wears the metal skin, else 0.
    selected:
    dw 0                                    // one byte per port

    ring_pointer:
    dw buffer

    setup_pointer:
    dw setup_neutral

    // @ Description
    // Replaces the two calls to ftDisplayMainDrawAll.
    // a0 = fighter object
    scope draw_all_: {
        lw      t0, 0x0084(a0)              // t0 = fighter struct
        lbu     t1, 0x000D(t0)              // t1 = port
        sltiu   at, t1, 0x0004
        beqz    at, _normal
        nop
        li      t2, selected
        addu    t2, t2, t1
        lbu     t2, 0x0000(t2)              // t2 = metal character id + 1, or 0
        lw      t3, 0x0008(t0)              // t3 = character id
        addiu   t3, t3, 0x0001
        bne     t2, t3, _normal             // not wearing the metal skin
        nop
        li      at, Global.current_screen
        lbu     t4, 0x0000(at)              // t4 = screen id
        addiu   at, t4, -0x001B             // the intro screens (0x1B - 0x2F) show their own fighters
        sltiu   at, at, 0x0015
        bnez    at, _normal
        nop

        // choose the setup list: lit for menus, plain or team coloured in matches
        li      t5, setup_menu
        addiu   at, t4, -0x0010             // character select screens are 0x10 - 0x14
        sltiu   at, at, 0x0005
        bnez    at, _chosen
        lli     at, Global.screen.RESULTS
        beq     at, t4, _chosen
        nop
        li      t5, setup_neutral
        lli     at, Global.screen.VS_BATTLE
        bne     at, t4, _chosen
        nop
        li      at, Global.match_info
        lw      at, 0x0000(at)              // at = match info
        lbu     at, 0x0002(at)              // at = 1 if team battle
        beqz    at, _chosen
        lbu     at, 0x000C(t0)              // at = team
        andi    at, at, 0x0003
        sll     at, at, 0x0002
        li      t5, team_setups
        addu    t5, t5, at
        lw      t5, 0x0000(t5)

        _chosen:
        li      at, setup_pointer
        sw      t5, 0x0000(at)

        addiu   sp, sp, -0x0030             // allocate stack space
        sw      ra, 0x0014(sp)
        sw      s0, 0x0018(sp)
        sw      s1, 0x001C(sp)
        li      s0, 0x800465B0              // s0 = address of the display list write pointer
        lw      s0, 0x0000(s0)              // s0 = first command this fighter will write
        sw      s0, 0x0020(sp)
        jal     0x800F24A0                  // ftDisplayMainDrawAll
        nop
        lw      s0, 0x0020(sp)              // s0 = first command written
        li      s1, 0x800465B0
        lw      s1, 0x0000(s1)              // s1 = end

        _loop:
        sltu    at, s0, s1
        beqz    at, _end
        nop
        lbu     t0, 0x0000(s0)              // t0 = command
        lli     at, 0x00DE                  // at = G_DL
        bne     t0, at, _next
        lbu     t0, 0x0004(s0)              // t0 = top byte of the list address
        lli     at, 0x0080
        bne     t0, at, _next
        nop
        lw      a0, 0x0004(s0)              // a0 = model display list
        jal     copy_
        lli     a1, 0x0000                  // a1 = depth
        sw      v0, 0x0004(s0)              // draw the metal copy instead

        _next:
        b       _loop
        addiu   s0, s0, 0x0008

        _end:
        lw      ra, 0x0014(sp)
        lw      s0, 0x0018(sp)
        lw      s1, 0x001C(sp)
        jr      ra
        addiu   sp, sp, 0x0030              // deallocate stack space

        _normal:
        j       0x800F24A0                  // ftDisplayMainDrawAll
        nop
    }

    // @ Description
    // Makes a metal copy of a display list, and of the lists it calls.
    // a0 = display list
    // a1 = depth (0 = called by the fighter drawing code)
    // v0 = copy, or the original list if it draws nothing
    scope copy_: {
        addiu   sp, sp, -0x0030             // allocate stack space
        sw      ra, 0x0014(sp)
        sw      s0, 0x0018(sp)
        sw      s1, 0x001C(sp)
        sw      s2, 0x0020(sp)
        sw      s3, 0x0024(sp)
        sw      s4, 0x0028(sp)
        sw      s5, 0x002C(sp)
        lli     s5, 0x0000                  // s5 = 1 while copying a see-through (cutout) part
        or      s0, a0, r0                  // s0 = read pointer
        or      s3, a1, r0                  // s3 = depth
        or      s1, a0, r0                  // s1 = return value

        // count the commands, and check that the list draws something
        or      t0, a0, r0
        lli     t1, 0x0000                  // t1 = number of commands
        lli     t2, 0x0000                  // t2 = draws something
        _measure:
        lw      t3, 0x0000(t0)
        srl     t4, t3, 0x0018              // t4 = command
        addiu   t1, t1, 0x0001
        lli     at, 0x00DF                  // G_ENDDL
        beq     t4, at, _measured
        lli     at, 0x00E2                  // G_SETOTHERMODE_L can add a command to the copy
        beql    t4, at, pc() + 8
        addiu   t1, t1, 0x0001
        addiu   at, t4, -0x0005             // G_TRI1, G_TRI2, G_QUAD are 5, 6, 7
        sltiu   at, at, 0x0003
        bnezl   at, pc() + 8
        lli     t2, 0x0001
        lli     at, 0x0001                  // G_VTX
        beql    t4, at, pc() + 8
        lli     t2, 0x0001
        lli     at, 0x00DE                  // G_DL
        bne     t4, at, _measure_next
        nop
        lli     t2, 0x0001
        lui     at, 0x0001
        and     at, t3, at                  // a branch (not a call) ends the list
        bnez    at, _measured
        nop
        _measure_next:
        sltiu   at, t1, 1000
        beqz    at, _end                    // this is not a display list we understand
        nop
        b       _measure
        addiu   t0, t0, 0x0008

        _measured:
        beqz    t2, _end
        nop

        // take room for the commands (and the few we add) from the ring
        addiu   t1, t1, 0x0004
        sll     t1, t1, 0x0003              // t1 = bytes
        li      t0, ring_pointer
        lw      s1, 0x0000(t0)
        addu    t3, s1, t1
        li      at, buffer + BUFFER_SIZE
        sltu    at, at, t3
        beqz    at, _fits
        nop
        li      s1, buffer
        addu    t3, s1, t1
        _fits:
        sw      t3, 0x0000(t0)

        lui     at, 0x2000
        or      s2, s1, at                  // s2 = write pointer (uncached, so the RCP sees it)

        bnez    s3, _loop
        nop
        lui     t0, 0xDE00                  // the first list starts by calling the setup list
        sw      t0, 0x0000(s2)
        li      t0, setup_pointer
        lw      t0, 0x0000(t0)
        sw      t0, 0x0004(s2)
        addiu   s2, s2, 0x0008

        _loop:
        lw      t0, 0x0000(s0)
        lw      t1, 0x0004(s0)
        addiu   s0, s0, 0x0008
        srl     t2, t0, 0x0018              // t2 = command

        lli     at, 0x00DF                  // G_ENDDL
        beq     t2, at, _finish
        lli     at, 0x00DE                  // G_DL
        beq     t2, at, _call
        lli     at, 0x00E2                  // G_SETOTHERMODE_L
        beq     t2, at, _rendermode
        nop
        bnez    s5, _write                  // cutout parts keep their own texture and colour
        lli     at, 0x00FC                  // G_SETCOMBINE
        beq     t2, at, _remove
        lli     at, 0x00FD                  // G_SETTIMG
        beq     t2, at, _remove
        lli     at, 0x00F0                  // G_LOADTLUT
        beq     t2, at, _remove
        lli     at, 0x00F2                  // G_SETTILESIZE
        beq     t2, at, _remove
        lli     at, 0x00F3                  // G_LOADBLOCK
        beq     t2, at, _remove
        lli     at, 0x00F4                  // G_LOADTILE
        beq     t2, at, _remove
        lli     at, 0x00F5                  // G_SETTILE
        beq     t2, at, _remove
        lli     at, 0x00D7                  // G_TEXTURE
        beq     t2, at, _remove
        lli     at, 0x00FA                  // G_SETPRIMCOLOR
        beq     t2, at, _remove
        lli     at, 0x00DB                  // G_MOVEWORD
        beq     t2, at, _moveword
        lli     at, 0x00DC                  // G_MOVEMEM
        beq     t2, at, _movemem
        lli     at, 0x0002                  // G_MODIFYVTX
        beq     t2, at, _modifyvtx
        lli     at, 0x00D9                  // G_GEOMETRYMODE
        beq     t2, at, _geometry
        lli     at, 0x00E3                  // G_SETOTHERMODE_H
        bne     t2, at, _write
        nop
        li      at, 0xE3001001              // texture palette mode: keep ours on
        beql    t0, at, _write
        lli     t1, 0x8000
        b       _write
        nop

        // A render mode which cuts holes using the texture (CVG_X_ALPHA) marks a flat cutout, such
        // as Goemon's coin. Drawn in metal it would be a solid square, so it is left as it was.
        _rendermode:
        li      at, 0xE200001C              // render mode
        bne     t0, at, _write
        andi    at, t1, 0x1000              // at = not 0 if CVG_X_ALPHA
        beqz    at, _solid
        nop
        bnez    s5, _write
        lli     s5, 0x0001
        lui     at, 0xD9FB
        ori     at, at, 0xFFFF
        sw      at, 0x0000(s2)              // texture generation off
        sw      r0, 0x0004(s2)
        b       _write
        addiu   s2, s2, 0x0008
        _solid:
        beqz    s5, _write
        lli     s5, 0x0000
        lui     at, 0xDE00
        sw      at, 0x0000(s2)              // back to metal
        li      at, setup_pointer
        lw      at, 0x0000(at)
        sw      at, 0x0004(s2)
        b       _write
        addiu   s2, s2, 0x0008

        _moveword:
        srl     t3, t0, 0x0010
        andi    t3, t3, 0x00FF
        lli     at, 0x000A                  // light colour
        beq     t3, at, _remove
        nop
        b       _write
        nop

        _movemem:
        andi    t3, t0, 0x00FF
        lli     at, 0x000A                  // light
        beq     t3, at, _remove
        nop
        b       _write
        nop

        _modifyvtx:
        srl     t3, t0, 0x0010
        andi    t3, t3, 0x00FF
        lli     at, 0x0014                  // texture coordinates (ours come from the reflection)
        beq     t3, at, _remove
        nop
        b       _write
        nop

        _geometry:
        lui     at, 0x0006                  // never turn lighting or texture generation off
        or      t0, t0, at
        li      at, 0xFFF7FFFF              // never turn linear texture generation on
        b       _write
        and     t1, t1, at

        _remove:
        lli     t0, 0x0000                  // G_NOOP
        lli     t1, 0x0000

        _write:
        sw      t0, 0x0000(s2)
        sw      t1, 0x0004(s2)
        b       _loop
        addiu   s2, s2, 0x0008

        _call:
        lui     at, 0x0001
        and     s4, t0, at                  // s4 = not 0 if this is a branch, which ends the list
        beqz    s5, _call_metal
        nop
        beqz    s4, _write                  // inside a cutout part, call the list as it is
        nop
        lli     s5, 0x0000
        lui     at, 0xDE00
        sw      at, 0x0000(s2)              // back to metal before leaving this list
        li      at, setup_pointer
        lw      at, 0x0000(at)
        sw      at, 0x0004(s2)
        addiu   s2, s2, 0x0008
        _call_metal:
        srl     t3, t1, 0x0018              // t3 = segment
        lli     at, 0x000E                  // segment E holds the model's own textures
        bne     t3, at, _not_material
        nop
        beqz    s4, _remove
        nop
        b       _finish_end
        nop
        _not_material:
        lli     at, 0x0080
        bne     t3, at, _write
        sltiu   at, s3, 0x0008
        beqz    at, _write
        nop
        or      a0, t1, r0
        jal     copy_
        addiu   a1, s3, 0x0001
        lui     t0, 0xDE00                  // call the copy
        bnez    s4, _branch
        nop
        sw      t0, 0x0000(s2)
        sw      v0, 0x0004(s2)
        b       _loop
        addiu   s2, s2, 0x0008

        _branch:
        bnez    s3, _branch_inner
        nop
        sw      t0, 0x0000(s2)              // first list: call, then restore
        sw      v0, 0x0004(s2)
        addiu   s2, s2, 0x0008
        b       _finish_end
        nop
        _branch_inner:
        lui     t0, 0xDE01
        sw      t0, 0x0000(s2)
        sw      v0, 0x0004(s2)
        b       _end
        nop

        _finish:
        _finish_end:
        bnez    s3, _finish_inner
        nop
        lui     t0, 0xDE01                  // first list ends by restoring the usual settings
        sw      t0, 0x0000(s2)
        li      t0, setup_restore
        b       _end
        sw      t0, 0x0004(s2)
        _finish_inner:
        beqz    s5, _finish_return
        nop
        lui     t0, 0xDE00                  // the caller expects the metal settings
        sw      t0, 0x0000(s2)
        li      t0, setup_pointer
        lw      t0, 0x0000(t0)
        sw      t0, 0x0004(s2)
        addiu   s2, s2, 0x0008
        _finish_return:
        lui     t0, 0xDF00
        sw      t0, 0x0000(s2)
        sw      r0, 0x0004(s2)

        _end:
        or      v0, s1, r0
        lw      ra, 0x0014(sp)
        lw      s0, 0x0018(sp)
        lw      s1, 0x001C(sp)
        lw      s2, 0x0020(sp)
        lw      s3, 0x0024(sp)
        lw      s4, 0x0028(sp)
        lw      s5, 0x002C(sp)
        jr      ra
        addiu   sp, sp, 0x0030              // deallocate stack space
    }

    // @ Description
    // Picking a character (again) gives the normal colour, so the metal skin comes off.
    // These patch the start of the "place token" function of each character select screen.
    // macro arguments: a0 = the port holding the cursor
    macro clear_held(slots, size, held_offset) {
        lli     t0, {size}
        multu   a0, t0
        mflo    t0
        li      t1, {slots}
        addu    t0, t0, t1
        lw      t0, {held_offset}(t0)       // t0 = port of the token being placed
        sltiu   at, t0, 0x0004
        beqz    at, pc() + 24
        nop
        li      t1, Metal.selected
        addu    t1, t1, t0
        sb      r0, 0x0000(t1)
    }

    scope pick_vs_: {
        OS.patch_start(0x12FEF4, 0x80131C74)
        j       pick_vs_
        nop
        OS.patch_end()

        clear_held(0x8013BA88, 0x00BC, 0x0080)
        addiu   v1, r0, 0x00BC              // original line 1
        j       0x80131C7C
        multu   a0, v1                      // original line 2
    }

    scope pick_training_: {
        OS.patch_start(0x141138, 0x80131B58)
        j       pick_training_
        nop
        OS.patch_end()

        clear_held(0x80138558, 0x00B8, 0x007C)
        addiu   v1, r0, 0x00B8              // original line 1
        j       0x80131B60
        multu   a0, v1                      // original line 2
    }

    scope pick_1p_: {
        OS.patch_start(0x13A584, 0x80132384)
        j       pick_1p_
        nop
        OS.patch_end()

        li      t1, Metal.selected
        sw      r0, 0x0000(t1)              // one player mode: no port keeps the skin
        addiu   sp, sp, -0x0028             // original line 1
        j       0x8013238C
        sw      s0, 0x0018(sp)              // original line 2
    }

    scope pick_bonus_: {
        OS.patch_start(0x147FA4, 0x80131F74)
        j       pick_bonus_
        nop
        OS.patch_end()

        li      t1, Metal.selected
        sw      r0, 0x0000(t1)              // one player mode: no port keeps the skin
        addiu   sp, sp, -0x0028             // original line 1
        j       0x80131F7C
        sw      s0, 0x0018(sp)              // original line 2
    }

    // the two places in ftDisplayMainProcDisplay which draw a fighter
    OS.patch_start(0x6E6D0, 0x800F2ED0)
    jal     Metal.draw_all_
    OS.patch_end()
    OS.patch_start(0x6E6F0, 0x800F2EF0)
    jal     Metal.draw_all_
    OS.patch_end()

    // display list data

    OS.align(8)
    reflection_texture:
    insert "metal_skin/env.ci4"             // 32x32, 16 colours, from Metal Mario
    reflection_palette:
    insert "metal_skin/env.tlut"

    OS.align(16)
    lookat_x:
    dw 0x00000000, 0x00000000, 0x7F000000, 0x00000000
    lookat_y:
    dw 0x00800000, 0x00800000, 0x007F0000, 0x00000000

    // the state Metal Mario's own lists set up, with a chosen light colour
    macro setup_list(light) {
        dw 0xE7000000, 0x00000000
        dw 0xD9FFFFFF, 0x00060000           // lighting and texture generation on
        dw 0xDB0A0000, {light}
        dw 0xDB0A0004, {light}
        dw 0xDB0A0018, {light}
        dw 0xDB0A001C, {light}
        dw 0xE3001001, 0x00008000           // palette textures on
        dw 0xFC127E05, 0xFF17F3FF           // combine mode
        dw 0xFA000000, 0xFFFFFFFF
        dw 0xE8000000, 0x00000000
        dw 0xF5000100, 0x05000000
        dw 0xF5500000, 0x07014050
        dw 0xF5400400, 0x00014050
        dw 0xFD100000, Metal.reflection_palette
        dw 0xE6000000, 0x00000000
        dw 0xF0000000, 0x0503C000           // load palette
        dw 0xE7000000, 0x00000000
        dw 0xD7000002, 0x07FF07FF
        dw 0xF2000000, 0x0007C07C
        dw 0xFD500000, Metal.reflection_texture
        dw 0xE6000000, 0x00000000
        dw 0xF3000000, 0x070FF400           // load texture
        dw 0xE7000000, 0x00000000
        dw 0xDF000000, 0x00000000
    }

    OS.align(8)
    setup_menu:                             // menus have no camera to aim the reflection
    dw 0xDC08000A, lookat_x
    dw 0xDC08030A, lookat_y
    setup_list(0xFFFFFF00)
    setup_neutral:
    setup_list(0xFFFFFF00)
    setup_red:
    setup_list(0xFF808000)
    setup_blue:
    setup_list(0x90A0FF00)
    setup_green:
    setup_list(0x80FF9000)
    setup_yellow:
    setup_list(0xFFF07000)

    setup_restore:
    dw 0xE7000000, 0x00000000
    dw 0xD9FBFFFF, 0x00000000               // texture generation off
    dw 0xE3001001, 0x00000000               // palette textures off
    dw 0xDF000000, 0x00000000

    team_setups:
    dw setup_red, setup_blue, setup_green, setup_yellow

    OS.align(16)
    buffer:
    fill BUFFER_SIZE
}

} // __METAL__
