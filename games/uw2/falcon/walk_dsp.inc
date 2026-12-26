; -----------------------------------------------------------------------------
; The DSP's side of the walk: build.py puts it in the place of F030TREX's
; cmd_frame and cmd_picture.  Target artefact: no DOS counterpart.
; FRAME: 12 matrix words; the number of corners, two words each; the number of
; triangles, five words each: the corners' addresses and their U and V.  It only
; stores them, so the 68030 need not wait.  PICTURE turns, tests and draws.
; -----------------------------------------------------------------------------
;;; frame
cmd_frame
	move	#matrix,r4
	do	#12,frame_matrix
	jclr	#m_hrdf,x:<<m_hsr,*
	movep	x:<<m_hrx,y:(r4)+
frame_matrix
	GETW	x0
	move	x0,y:>nvert
	tfr	x0,a	#>xproj,x1
	asl	a			; words
	move	a1,x0
	add	x1,a			; behind the place that the turned ones
	move	a1,r1			; need up to there
	do	x0,frame_corners
	jclr	#m_hrdf,x:<<m_hsr,*
	movep	x:<<m_hrx,x:(r1)+
frame_corners
	GETW	x0
	move	x0,y:>ntri
	move	#>ytri,r6
	move	#>xuv,r1
	do	x0,frame_triangles
	jclr	#m_hrdf,x:<<m_hsr,*
	movep	x:<<m_hrx,y:(r6)+
	jclr	#m_hrdf,x:<<m_hsr,*
	movep	x:<<m_hrx,y:(r6)+
	jclr	#m_hrdf,x:<<m_hsr,*
	movep	x:<<m_hrx,y:(r6)+
	jclr	#m_hrdf,x:<<m_hsr,*
	movep	x:<<m_hrx,x:(r1)+
	jclr	#m_hrdf,x:<<m_hsr,*
	movep	x:<<m_hrx,x:(r1)+
frame_triangles
	jmp	<main_loop

;;; picture
cmd_picture
	move	#>over_frame,r0
	jsr	<overlay
	move	y:>nvert,x0
	tfr	x0,a	#>xproj,x1
	asl	a	#matrix,r4
	add	x1,a	#>xproj+3,r1
	move	a1,r5			; the corners as they came
	move	#>tv,r0
	move	#11,m4
	move	#>-2,n0
	move	#7,n1
	move	y:>nvert,x0
	do	x0,vertex_end
	move	x:(r5)+,x0		; x<<8 | y>>8 & $ff
@VERTEX
vertex_end
	move	#-1,m4
	move	#>over_picture,r0
	jsr	<overlay
	; Front faces that have all corners, one behind the other as they came
	move	#>ytri,r6
	move	#>xnode-1,r5
	move	#node,r4
	move	y:>ntri,x0
	move	y:(r6)+,r0
	do	x0,cull_end
	move	y:(r6)+,r1
	move	y:(r6)+,r2
	move	x:(r0)+,x0
	move	x:(r1)+,a
	sub	x0,a	x:(r2)+,b
	sub	x0,b	x:(r0)+,x1	a,y0
	move		x:(r1)+,a	b,y1
	sub	x1,a	x:(r2)+,b
	sub	x1,b	a,x0
	move	b,x1
	mpy	x1,y0,a	(r5)+
	mac	-x0,y1,a
	jle	<cull_next
	move	x:(r0),a
	move	x:(r1),x0
	or	x0,a	x:(r2),x1
	or	x1,a
	jmi	<cull_next
	move	r5,x:(r4)
	move	r5,r4
cull_next
	move	y:(r6)+,r0
cull_end
	clr	a
	move	a,x:(r4)
	jmp	<build
