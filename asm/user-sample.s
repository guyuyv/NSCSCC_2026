.text
.p2align 2
.global _start

_start:
	lu12i.w $a0, 0x1c200
	lu12i.w $a2, 0x00020
	lu12i.w $a3, 0x1c400

	addi.w 	$a1,$a0,0x4

    beq     $a2, $zero, .dot_done
.dot_loop:
	addi.w  $a2, $a2, -1
	addi.w  $t4,$zero,16

    ld.w    $t1, $a0, 0
    ld.w    $t2, $a1, 0

    addi.w  $a0, $a0, 8
    addi.w  $a1, $a1, 8

	xor 	$a4,$t1,$t2
	addi.w 	$t0, $zero, 0
	addi.w 	$t3, $zero, 8
	
	.pop_loop:
	andi $t5, $a4, 1
    add.w $t0, $t0, $t5
    srli.w $a4, $a4, 1
	andi $t5, $a4, 1
    add.w $t0, $t0, $t5
    srli.w $a4, $a4, 1
	andi $t5, $a4, 1
    add.w $t0, $t0, $t5
    srli.w $a4, $a4, 1
	andi $t5, $a4, 1
    add.w $t0, $t0, $t5
    srli.w $a4, $a4, 1
    addi.w $t3, $t3, -1
    bne $t3, $zero, .pop_loop

	sub.w $t4,$t4,$t0

	slli.w $t5,$t4,1

	st.w   $t5, $a3, 0  

	addi.w  $t4,$zero,16

    addi.w  $a3, $a3, 4

    ld.w    $t1, $a0, 0
    ld.w    $t2, $a1, 0

    addi.w  $a0, $a0, 8
    addi.w  $a1, $a1, 8

	xor 	$a4,$t1,$t2
	addi.w 	$t0, $zero, 0
	addi.w 	$t3, $zero, 8
	
	.pl_loop:
	andi $t5, $a4, 1
    add.w $t0, $t0, $t5
    srli.w $a4, $a4, 1
	andi $t5, $a4, 1
    add.w $t0, $t0, $t5
    srli.w $a4, $a4, 1
	andi $t5, $a4, 1
    add.w $t0, $t0, $t5
    srli.w $a4, $a4, 1
	andi $t5, $a4, 1
    add.w $t0, $t0, $t5
    srli.w $a4, $a4, 1
    addi.w $t3, $t3, -1
    bne $t3, $zero, .pl_loop

	sub.w $t4,$t4,$t0

	slli.w $t5,$t4,1

	st.w   $t5, $a3, 0  

    addi.w  $a3, $a3, 4 


    bne     $a2, $zero, .dot_loop
.dot_done:
    jirl    $zero, $ra, 0
