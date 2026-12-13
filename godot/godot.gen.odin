package godot

import __bindgen_gde "godot:gdext"
import "base:intrinsics"

// Class handles. Each engine class has an opaque, zero-size `<Name>_Class` struct that
// embeds its parent's struct with `using`; the handle `<Name>` is a pointer to it and
// holds the engine object pointer that ptrcall passes. The embedding gives Odin the
// class hierarchy: a derived handle converts implicitly to any base handle
// (`Sprite2d` -> `Node2d` -> `Canvas_Item` -> `Node` -> `Object`), an unrelated handle
// does not (`Label` -> `Node2d` is a compile error), and a downcast is explicit
// (`cast(Label)node` is unchecked, `cast_class(node, Label)` asks the engine).
// `Object_Class` and `Ref_Counted_Class` are declared in Variant.odin.
Aes_Context_Class :: struct { using _: Ref_Counted_Class }
Aes_Context :: ^Aes_Context_Class
A_Star2d_Class :: struct { using _: Ref_Counted_Class }
A_Star2d :: ^A_Star2d_Class
A_Star3d_Class :: struct { using _: Ref_Counted_Class }
A_Star3d :: ^A_Star3d_Class
A_Star_Grid2d_Class :: struct { using _: Ref_Counted_Class }
A_Star_Grid2d :: ^A_Star_Grid2d_Class
Accept_Dialog_Class :: struct { using _: Window_Class }
Accept_Dialog :: ^Accept_Dialog_Class
Accessibility_Server_Class :: struct { using _: Object_Class }
Accessibility_Server :: ^Accessibility_Server_Class
Aim_Modifier3d_Class :: struct { using _: Bone_Constraint3d_Class }
Aim_Modifier3d :: ^Aim_Modifier3d_Class
Animatable_Body2d_Class :: struct { using _: Static_Body2d_Class }
Animatable_Body2d :: ^Animatable_Body2d_Class
Animatable_Body3d_Class :: struct { using _: Static_Body3d_Class }
Animatable_Body3d :: ^Animatable_Body3d_Class
Animated_Sprite2d_Class :: struct { using _: Node2d_Class }
Animated_Sprite2d :: ^Animated_Sprite2d_Class
Animated_Sprite3d_Class :: struct { using _: Sprite_Base3d_Class }
Animated_Sprite3d :: ^Animated_Sprite3d_Class
Animated_Texture_Class :: struct { using _: Texture2d_Class }
Animated_Texture :: ^Animated_Texture_Class
Animation_Class :: struct { using _: Resource_Class }
Animation :: ^Animation_Class
Animation_Library_Class :: struct { using _: Resource_Class }
Animation_Library :: ^Animation_Library_Class
Animation_Mixer_Class :: struct { using _: Node_Class }
Animation_Mixer :: ^Animation_Mixer_Class
Animation_Node_Class :: struct { using _: Resource_Class }
Animation_Node :: ^Animation_Node_Class
Animation_Node_Add2_Class :: struct { using _: Animation_Node_Sync_Class }
Animation_Node_Add2 :: ^Animation_Node_Add2_Class
Animation_Node_Add3_Class :: struct { using _: Animation_Node_Sync_Class }
Animation_Node_Add3 :: ^Animation_Node_Add3_Class
Animation_Node_Animation_Class :: struct { using _: Animation_Root_Node_Class }
Animation_Node_Animation :: ^Animation_Node_Animation_Class
Animation_Node_Blend2_Class :: struct { using _: Animation_Node_Sync_Class }
Animation_Node_Blend2 :: ^Animation_Node_Blend2_Class
Animation_Node_Blend3_Class :: struct { using _: Animation_Node_Sync_Class }
Animation_Node_Blend3 :: ^Animation_Node_Blend3_Class
Animation_Node_Blend_Space1d_Class :: struct { using _: Animation_Root_Node_Class }
Animation_Node_Blend_Space1d :: ^Animation_Node_Blend_Space1d_Class
Animation_Node_Blend_Space2d_Class :: struct { using _: Animation_Root_Node_Class }
Animation_Node_Blend_Space2d :: ^Animation_Node_Blend_Space2d_Class
Animation_Node_Blend_Tree_Class :: struct { using _: Animation_Root_Node_Class }
Animation_Node_Blend_Tree :: ^Animation_Node_Blend_Tree_Class
Animation_Node_Extension_Class :: struct { using _: Animation_Node_Class }
Animation_Node_Extension :: ^Animation_Node_Extension_Class
Animation_Node_Observer_Class :: struct { using _: Resource_Class }
Animation_Node_Observer :: ^Animation_Node_Observer_Class
Animation_Node_Observer_Blend_Space_Class :: struct { using _: Animation_Node_Observer_Class }
Animation_Node_Observer_Blend_Space :: ^Animation_Node_Observer_Blend_Space_Class
Animation_Node_Observer_One_Shot_Class :: struct { using _: Animation_Node_Observer_Class }
Animation_Node_Observer_One_Shot :: ^Animation_Node_Observer_One_Shot_Class
Animation_Node_Observer_Transition_Class :: struct { using _: Animation_Node_Observer_Class }
Animation_Node_Observer_Transition :: ^Animation_Node_Observer_Transition_Class
Animation_Node_One_Shot_Class :: struct { using _: Animation_Node_Sync_Class }
Animation_Node_One_Shot :: ^Animation_Node_One_Shot_Class
Animation_Node_Output_Class :: struct { using _: Animation_Node_Class }
Animation_Node_Output :: ^Animation_Node_Output_Class
Animation_Node_State_Machine_Class :: struct { using _: Animation_Root_Node_Class }
Animation_Node_State_Machine :: ^Animation_Node_State_Machine_Class
Animation_Node_State_Machine_Playback_Class :: struct { using _: Resource_Class }
Animation_Node_State_Machine_Playback :: ^Animation_Node_State_Machine_Playback_Class
Animation_Node_State_Machine_Transition_Class :: struct { using _: Resource_Class }
Animation_Node_State_Machine_Transition :: ^Animation_Node_State_Machine_Transition_Class
Animation_Node_Sub2_Class :: struct { using _: Animation_Node_Sync_Class }
Animation_Node_Sub2 :: ^Animation_Node_Sub2_Class
Animation_Node_Sync_Class :: struct { using _: Animation_Node_Class }
Animation_Node_Sync :: ^Animation_Node_Sync_Class
Animation_Node_Time_Scale_Class :: struct { using _: Animation_Node_Class }
Animation_Node_Time_Scale :: ^Animation_Node_Time_Scale_Class
Animation_Node_Time_Seek_Class :: struct { using _: Animation_Node_Class }
Animation_Node_Time_Seek :: ^Animation_Node_Time_Seek_Class
Animation_Node_Transition_Class :: struct { using _: Animation_Node_Sync_Class }
Animation_Node_Transition :: ^Animation_Node_Transition_Class
Animation_Player_Class :: struct { using _: Animation_Mixer_Class }
Animation_Player :: ^Animation_Player_Class
Animation_Root_Node_Class :: struct { using _: Animation_Node_Class }
Animation_Root_Node :: ^Animation_Root_Node_Class
Animation_Tree_Class :: struct { using _: Animation_Mixer_Class }
Animation_Tree :: ^Animation_Tree_Class
Area2d_Class :: struct { using _: Collision_Object2d_Class }
Area2d :: ^Area2d_Class
Area3d_Class :: struct { using _: Collision_Object3d_Class }
Area3d :: ^Area3d_Class
Area_Light3d_Class :: struct { using _: Light3d_Class }
Area_Light3d :: ^Area_Light3d_Class
Array_Mesh_Class :: struct { using _: Mesh_Class }
Array_Mesh :: ^Array_Mesh_Class
Array_Occluder3d_Class :: struct { using _: Occluder3d_Class }
Array_Occluder3d :: ^Array_Occluder3d_Class
Aspect_Ratio_Container_Class :: struct { using _: Container_Class }
Aspect_Ratio_Container :: ^Aspect_Ratio_Container_Class
Atlas_Texture_Class :: struct { using _: Texture2d_Class }
Atlas_Texture :: ^Atlas_Texture_Class
Audio_Bus_Layout_Class :: struct { using _: Resource_Class }
Audio_Bus_Layout :: ^Audio_Bus_Layout_Class
Audio_Effect_Class :: struct { using _: Resource_Class }
Audio_Effect :: ^Audio_Effect_Class
Audio_Effect_Amplify_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Amplify :: ^Audio_Effect_Amplify_Class
Audio_Effect_Band_Limit_Filter_Class :: struct { using _: Audio_Effect_Filter_Class }
Audio_Effect_Band_Limit_Filter :: ^Audio_Effect_Band_Limit_Filter_Class
Audio_Effect_Band_Pass_Filter_Class :: struct { using _: Audio_Effect_Filter_Class }
Audio_Effect_Band_Pass_Filter :: ^Audio_Effect_Band_Pass_Filter_Class
Audio_Effect_Capture_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Capture :: ^Audio_Effect_Capture_Class
Audio_Effect_Chorus_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Chorus :: ^Audio_Effect_Chorus_Class
Audio_Effect_Compressor_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Compressor :: ^Audio_Effect_Compressor_Class
Audio_Effect_Delay_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Delay :: ^Audio_Effect_Delay_Class
Audio_Effect_Distortion_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Distortion :: ^Audio_Effect_Distortion_Class
Audio_Effect_Eq_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Eq :: ^Audio_Effect_Eq_Class
Audio_Effect_Eq10_Class :: struct { using _: Audio_Effect_Eq_Class }
Audio_Effect_Eq10 :: ^Audio_Effect_Eq10_Class
Audio_Effect_Eq21_Class :: struct { using _: Audio_Effect_Eq_Class }
Audio_Effect_Eq21 :: ^Audio_Effect_Eq21_Class
Audio_Effect_Eq6_Class :: struct { using _: Audio_Effect_Eq_Class }
Audio_Effect_Eq6 :: ^Audio_Effect_Eq6_Class
Audio_Effect_Filter_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Filter :: ^Audio_Effect_Filter_Class
Audio_Effect_Hard_Limiter_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Hard_Limiter :: ^Audio_Effect_Hard_Limiter_Class
Audio_Effect_High_Pass_Filter_Class :: struct { using _: Audio_Effect_Filter_Class }
Audio_Effect_High_Pass_Filter :: ^Audio_Effect_High_Pass_Filter_Class
Audio_Effect_High_Shelf_Filter_Class :: struct { using _: Audio_Effect_Filter_Class }
Audio_Effect_High_Shelf_Filter :: ^Audio_Effect_High_Shelf_Filter_Class
Audio_Effect_Instance_Class :: struct { using _: Ref_Counted_Class }
Audio_Effect_Instance :: ^Audio_Effect_Instance_Class
Audio_Effect_Limiter_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Limiter :: ^Audio_Effect_Limiter_Class
Audio_Effect_Low_Pass_Filter_Class :: struct { using _: Audio_Effect_Filter_Class }
Audio_Effect_Low_Pass_Filter :: ^Audio_Effect_Low_Pass_Filter_Class
Audio_Effect_Low_Shelf_Filter_Class :: struct { using _: Audio_Effect_Filter_Class }
Audio_Effect_Low_Shelf_Filter :: ^Audio_Effect_Low_Shelf_Filter_Class
Audio_Effect_Notch_Filter_Class :: struct { using _: Audio_Effect_Filter_Class }
Audio_Effect_Notch_Filter :: ^Audio_Effect_Notch_Filter_Class
Audio_Effect_Panner_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Panner :: ^Audio_Effect_Panner_Class
Audio_Effect_Phaser_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Phaser :: ^Audio_Effect_Phaser_Class
Audio_Effect_Pitch_Shift_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Pitch_Shift :: ^Audio_Effect_Pitch_Shift_Class
Audio_Effect_Record_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Record :: ^Audio_Effect_Record_Class
Audio_Effect_Reverb_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Reverb :: ^Audio_Effect_Reverb_Class
Audio_Effect_Spectrum_Analyzer_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Spectrum_Analyzer :: ^Audio_Effect_Spectrum_Analyzer_Class
Audio_Effect_Spectrum_Analyzer_Instance_Class :: struct { using _: Audio_Effect_Instance_Class }
Audio_Effect_Spectrum_Analyzer_Instance :: ^Audio_Effect_Spectrum_Analyzer_Instance_Class
Audio_Effect_Stereo_Enhance_Class :: struct { using _: Audio_Effect_Class }
Audio_Effect_Stereo_Enhance :: ^Audio_Effect_Stereo_Enhance_Class
Audio_Listener2d_Class :: struct { using _: Node2d_Class }
Audio_Listener2d :: ^Audio_Listener2d_Class
Audio_Listener3d_Class :: struct { using _: Node3d_Class }
Audio_Listener3d :: ^Audio_Listener3d_Class
Audio_Sample_Class :: struct { using _: Ref_Counted_Class }
Audio_Sample :: ^Audio_Sample_Class
Audio_Sample_Playback_Class :: struct { using _: Ref_Counted_Class }
Audio_Sample_Playback :: ^Audio_Sample_Playback_Class
Audio_Server_Class :: struct { using _: Object_Class }
Audio_Server :: ^Audio_Server_Class
Audio_Stream_Class :: struct { using _: Resource_Class }
Audio_Stream :: ^Audio_Stream_Class
Audio_Stream_Generator_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Generator :: ^Audio_Stream_Generator_Class
Audio_Stream_Generator_Playback_Class :: struct { using _: Audio_Stream_Playback_Resampled_Class }
Audio_Stream_Generator_Playback :: ^Audio_Stream_Generator_Playback_Class
Audio_Stream_Interactive_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Interactive :: ^Audio_Stream_Interactive_Class
Audio_Stream_Mp3_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Mp3 :: ^Audio_Stream_Mp3_Class
Audio_Stream_Microphone_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Microphone :: ^Audio_Stream_Microphone_Class
Audio_Stream_Ogg_Vorbis_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Ogg_Vorbis :: ^Audio_Stream_Ogg_Vorbis_Class
Audio_Stream_Playback_Class :: struct { using _: Ref_Counted_Class }
Audio_Stream_Playback :: ^Audio_Stream_Playback_Class
Audio_Stream_Playback_Interactive_Class :: struct { using _: Audio_Stream_Playback_Class }
Audio_Stream_Playback_Interactive :: ^Audio_Stream_Playback_Interactive_Class
Audio_Stream_Playback_Ogg_Vorbis_Class :: struct { using _: Audio_Stream_Playback_Resampled_Class }
Audio_Stream_Playback_Ogg_Vorbis :: ^Audio_Stream_Playback_Ogg_Vorbis_Class
Audio_Stream_Playback_Playlist_Class :: struct { using _: Audio_Stream_Playback_Class }
Audio_Stream_Playback_Playlist :: ^Audio_Stream_Playback_Playlist_Class
Audio_Stream_Playback_Polyphonic_Class :: struct { using _: Audio_Stream_Playback_Class }
Audio_Stream_Playback_Polyphonic :: ^Audio_Stream_Playback_Polyphonic_Class
Audio_Stream_Playback_Resampled_Class :: struct { using _: Audio_Stream_Playback_Class }
Audio_Stream_Playback_Resampled :: ^Audio_Stream_Playback_Resampled_Class
Audio_Stream_Playback_Synchronized_Class :: struct { using _: Audio_Stream_Playback_Class }
Audio_Stream_Playback_Synchronized :: ^Audio_Stream_Playback_Synchronized_Class
Audio_Stream_Player_Class :: struct { using _: Node_Class }
Audio_Stream_Player :: ^Audio_Stream_Player_Class
Audio_Stream_Player2d_Class :: struct { using _: Node2d_Class }
Audio_Stream_Player2d :: ^Audio_Stream_Player2d_Class
Audio_Stream_Player3d_Class :: struct { using _: Node3d_Class }
Audio_Stream_Player3d :: ^Audio_Stream_Player3d_Class
Audio_Stream_Playlist_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Playlist :: ^Audio_Stream_Playlist_Class
Audio_Stream_Polyphonic_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Polyphonic :: ^Audio_Stream_Polyphonic_Class
Audio_Stream_Randomizer_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Randomizer :: ^Audio_Stream_Randomizer_Class
Audio_Stream_Synchronized_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Synchronized :: ^Audio_Stream_Synchronized_Class
Audio_Stream_Wav_Class :: struct { using _: Audio_Stream_Class }
Audio_Stream_Wav :: ^Audio_Stream_Wav_Class
Await_Tweener_Class :: struct { using _: Tweener_Class }
Await_Tweener :: ^Await_Tweener_Class
Back_Buffer_Copy_Class :: struct { using _: Node2d_Class }
Back_Buffer_Copy :: ^Back_Buffer_Copy_Class
Base_Button_Class :: struct { using _: Control_Class }
Base_Button :: ^Base_Button_Class
Base_Material3d_Class :: struct { using _: Material_Class }
Base_Material3d :: ^Base_Material3d_Class
Bit_Map_Class :: struct { using _: Resource_Class }
Bit_Map :: ^Bit_Map_Class
Blit_Material_Class :: struct { using _: Material_Class }
Blit_Material :: ^Blit_Material_Class
Bone2d_Class :: struct { using _: Node2d_Class }
Bone2d :: ^Bone2d_Class
Bone_Attachment3d_Class :: struct { using _: Node3d_Class }
Bone_Attachment3d :: ^Bone_Attachment3d_Class
Bone_Constraint3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Bone_Constraint3d :: ^Bone_Constraint3d_Class
Bone_Map_Class :: struct { using _: Resource_Class }
Bone_Map :: ^Bone_Map_Class
Bone_Space_Adjuster3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Bone_Space_Adjuster3d :: ^Bone_Space_Adjuster3d_Class
Bone_Twist_Disperser3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Bone_Twist_Disperser3d :: ^Bone_Twist_Disperser3d_Class
Box_Container_Class :: struct { using _: Container_Class }
Box_Container :: ^Box_Container_Class
Box_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Box_Mesh :: ^Box_Mesh_Class
Box_Occluder3d_Class :: struct { using _: Occluder3d_Class }
Box_Occluder3d :: ^Box_Occluder3d_Class
Box_Shape3d_Class :: struct { using _: Shape3d_Class }
Box_Shape3d :: ^Box_Shape3d_Class
Button_Class :: struct { using _: Base_Button_Class }
Button :: ^Button_Class
Button_Group_Class :: struct { using _: Resource_Class }
Button_Group :: ^Button_Group_Class
Ccdik3d_Class :: struct { using _: Iterate_Ik3d_Class }
Ccdik3d :: ^Ccdik3d_Class
Cpu_Particles2d_Class :: struct { using _: Node2d_Class }
Cpu_Particles2d :: ^Cpu_Particles2d_Class
Cpu_Particles3d_Class :: struct { using _: Geometry_Instance3d_Class }
Cpu_Particles3d :: ^Cpu_Particles3d_Class
Csg_Box3d_Class :: struct { using _: Csg_Primitive3d_Class }
Csg_Box3d :: ^Csg_Box3d_Class
Csg_Combiner3d_Class :: struct { using _: Csg_Shape3d_Class }
Csg_Combiner3d :: ^Csg_Combiner3d_Class
Csg_Cylinder3d_Class :: struct { using _: Csg_Primitive3d_Class }
Csg_Cylinder3d :: ^Csg_Cylinder3d_Class
Csg_Mesh3d_Class :: struct { using _: Csg_Primitive3d_Class }
Csg_Mesh3d :: ^Csg_Mesh3d_Class
Csg_Polygon3d_Class :: struct { using _: Csg_Primitive3d_Class }
Csg_Polygon3d :: ^Csg_Polygon3d_Class
Csg_Primitive3d_Class :: struct { using _: Csg_Shape3d_Class }
Csg_Primitive3d :: ^Csg_Primitive3d_Class
Csg_Shape3d_Class :: struct { using _: Geometry_Instance3d_Class }
Csg_Shape3d :: ^Csg_Shape3d_Class
Csg_Sphere3d_Class :: struct { using _: Csg_Primitive3d_Class }
Csg_Sphere3d :: ^Csg_Sphere3d_Class
Csg_Torus3d_Class :: struct { using _: Csg_Primitive3d_Class }
Csg_Torus3d :: ^Csg_Torus3d_Class
Callback_Tweener_Class :: struct { using _: Tweener_Class }
Callback_Tweener :: ^Callback_Tweener_Class
Camera2d_Class :: struct { using _: Node2d_Class }
Camera2d :: ^Camera2d_Class
Camera3d_Class :: struct { using _: Node3d_Class }
Camera3d :: ^Camera3d_Class
Camera_Attributes_Class :: struct { using _: Resource_Class }
Camera_Attributes :: ^Camera_Attributes_Class
Camera_Attributes_Physical_Class :: struct { using _: Camera_Attributes_Class }
Camera_Attributes_Physical :: ^Camera_Attributes_Physical_Class
Camera_Attributes_Practical_Class :: struct { using _: Camera_Attributes_Class }
Camera_Attributes_Practical :: ^Camera_Attributes_Practical_Class
Camera_Feed_Class :: struct { using _: Ref_Counted_Class }
Camera_Feed :: ^Camera_Feed_Class
Camera_Server_Class :: struct { using _: Object_Class }
Camera_Server :: ^Camera_Server_Class
Camera_Texture_Class :: struct { using _: Texture2d_Class }
Camera_Texture :: ^Camera_Texture_Class
Canvas_Group_Class :: struct { using _: Node2d_Class }
Canvas_Group :: ^Canvas_Group_Class
Canvas_Item_Class :: struct { using _: Node_Class }
Canvas_Item :: ^Canvas_Item_Class
Canvas_Item_Material_Class :: struct { using _: Material_Class }
Canvas_Item_Material :: ^Canvas_Item_Material_Class
Canvas_Layer_Class :: struct { using _: Node_Class }
Canvas_Layer :: ^Canvas_Layer_Class
Canvas_Modulate_Class :: struct { using _: Node2d_Class }
Canvas_Modulate :: ^Canvas_Modulate_Class
Canvas_Texture_Class :: struct { using _: Texture2d_Class }
Canvas_Texture :: ^Canvas_Texture_Class
Capsule_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Capsule_Mesh :: ^Capsule_Mesh_Class
Capsule_Shape2d_Class :: struct { using _: Shape2d_Class }
Capsule_Shape2d :: ^Capsule_Shape2d_Class
Capsule_Shape3d_Class :: struct { using _: Shape3d_Class }
Capsule_Shape3d :: ^Capsule_Shape3d_Class
Center_Container_Class :: struct { using _: Container_Class }
Center_Container :: ^Center_Container_Class
Chain_Ik3d_Class :: struct { using _: Ik_Modifier3d_Class }
Chain_Ik3d :: ^Chain_Ik3d_Class
Char_Fx_Transform_Class :: struct { using _: Ref_Counted_Class }
Char_Fx_Transform :: ^Char_Fx_Transform_Class
Character_Body2d_Class :: struct { using _: Physics_Body2d_Class }
Character_Body2d :: ^Character_Body2d_Class
Character_Body3d_Class :: struct { using _: Physics_Body3d_Class }
Character_Body3d :: ^Character_Body3d_Class
Check_Box_Class :: struct { using _: Button_Class }
Check_Box :: ^Check_Box_Class
Check_Button_Class :: struct { using _: Button_Class }
Check_Button :: ^Check_Button_Class
Circle_Shape2d_Class :: struct { using _: Shape2d_Class }
Circle_Shape2d :: ^Circle_Shape2d_Class
Class_Db_Class :: struct { using _: Object_Class }
Class_Db :: ^Class_Db_Class
Code_Edit_Class :: struct { using _: Text_Edit_Class }
Code_Edit :: ^Code_Edit_Class
Code_Highlighter_Class :: struct { using _: Syntax_Highlighter_Class }
Code_Highlighter :: ^Code_Highlighter_Class
Collision_Object2d_Class :: struct { using _: Node2d_Class }
Collision_Object2d :: ^Collision_Object2d_Class
Collision_Object3d_Class :: struct { using _: Node3d_Class }
Collision_Object3d :: ^Collision_Object3d_Class
Collision_Polygon2d_Class :: struct { using _: Node2d_Class }
Collision_Polygon2d :: ^Collision_Polygon2d_Class
Collision_Polygon3d_Class :: struct { using _: Node3d_Class }
Collision_Polygon3d :: ^Collision_Polygon3d_Class
Collision_Shape2d_Class :: struct { using _: Node2d_Class }
Collision_Shape2d :: ^Collision_Shape2d_Class
Collision_Shape3d_Class :: struct { using _: Node3d_Class }
Collision_Shape3d :: ^Collision_Shape3d_Class
Color_Palette_Class :: struct { using _: Resource_Class }
Color_Palette :: ^Color_Palette_Class
Color_Picker_Class :: struct { using _: V_Box_Container_Class }
Color_Picker :: ^Color_Picker_Class
Color_Picker_Button_Class :: struct { using _: Button_Class }
Color_Picker_Button :: ^Color_Picker_Button_Class
Color_Rect_Class :: struct { using _: Control_Class }
Color_Rect :: ^Color_Rect_Class
Compositor_Class :: struct { using _: Resource_Class }
Compositor :: ^Compositor_Class
Compositor_Effect_Class :: struct { using _: Resource_Class }
Compositor_Effect :: ^Compositor_Effect_Class
Compressed_Cubemap_Class :: struct { using _: Compressed_Texture_Layered_Class }
Compressed_Cubemap :: ^Compressed_Cubemap_Class
Compressed_Cubemap_Array_Class :: struct { using _: Compressed_Texture_Layered_Class }
Compressed_Cubemap_Array :: ^Compressed_Cubemap_Array_Class
Compressed_Texture2d_Class :: struct { using _: Texture2d_Class }
Compressed_Texture2d :: ^Compressed_Texture2d_Class
Compressed_Texture2d_Array_Class :: struct { using _: Compressed_Texture_Layered_Class }
Compressed_Texture2d_Array :: ^Compressed_Texture2d_Array_Class
Compressed_Texture3d_Class :: struct { using _: Texture3d_Class }
Compressed_Texture3d :: ^Compressed_Texture3d_Class
Compressed_Texture_Layered_Class :: struct { using _: Texture_Layered_Class }
Compressed_Texture_Layered :: ^Compressed_Texture_Layered_Class
Concave_Polygon_Shape2d_Class :: struct { using _: Shape2d_Class }
Concave_Polygon_Shape2d :: ^Concave_Polygon_Shape2d_Class
Concave_Polygon_Shape3d_Class :: struct { using _: Shape3d_Class }
Concave_Polygon_Shape3d :: ^Concave_Polygon_Shape3d_Class
Cone_Twist_Joint3d_Class :: struct { using _: Joint3d_Class }
Cone_Twist_Joint3d :: ^Cone_Twist_Joint3d_Class
Config_File_Class :: struct { using _: Ref_Counted_Class }
Config_File :: ^Config_File_Class
Confirmation_Dialog_Class :: struct { using _: Accept_Dialog_Class }
Confirmation_Dialog :: ^Confirmation_Dialog_Class
Container_Class :: struct { using _: Control_Class }
Container :: ^Container_Class
Control_Class :: struct { using _: Canvas_Item_Class }
Control :: ^Control_Class
Convert_Transform_Modifier3d_Class :: struct { using _: Bone_Constraint3d_Class }
Convert_Transform_Modifier3d :: ^Convert_Transform_Modifier3d_Class
Convex_Polygon_Shape2d_Class :: struct { using _: Shape2d_Class }
Convex_Polygon_Shape2d :: ^Convex_Polygon_Shape2d_Class
Convex_Polygon_Shape3d_Class :: struct { using _: Shape3d_Class }
Convex_Polygon_Shape3d :: ^Convex_Polygon_Shape3d_Class
Copy_Transform_Modifier3d_Class :: struct { using _: Bone_Constraint3d_Class }
Copy_Transform_Modifier3d :: ^Copy_Transform_Modifier3d_Class
Crypto_Class :: struct { using _: Ref_Counted_Class }
Crypto :: ^Crypto_Class
Crypto_Key_Class :: struct { using _: Resource_Class }
Crypto_Key :: ^Crypto_Key_Class
Cubemap_Class :: struct { using _: Image_Texture_Layered_Class }
Cubemap :: ^Cubemap_Class
Cubemap_Array_Class :: struct { using _: Image_Texture_Layered_Class }
Cubemap_Array :: ^Cubemap_Array_Class
Curve_Class :: struct { using _: Resource_Class }
Curve :: ^Curve_Class
Curve2d_Class :: struct { using _: Resource_Class }
Curve2d :: ^Curve2d_Class
Curve3d_Class :: struct { using _: Resource_Class }
Curve3d :: ^Curve3d_Class
Curve_Texture_Class :: struct { using _: Texture2d_Class }
Curve_Texture :: ^Curve_Texture_Class
Curve_Xyz_Texture_Class :: struct { using _: Texture2d_Class }
Curve_Xyz_Texture :: ^Curve_Xyz_Texture_Class
Cylinder_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Cylinder_Mesh :: ^Cylinder_Mesh_Class
Cylinder_Shape3d_Class :: struct { using _: Shape3d_Class }
Cylinder_Shape3d :: ^Cylinder_Shape3d_Class
Dpi_Texture_Class :: struct { using _: Texture2d_Class }
Dpi_Texture :: ^Dpi_Texture_Class
Dtls_Server_Class :: struct { using _: Ref_Counted_Class }
Dtls_Server :: ^Dtls_Server_Class
Damped_Spring_Joint2d_Class :: struct { using _: Joint2d_Class }
Damped_Spring_Joint2d :: ^Damped_Spring_Joint2d_Class
Decal_Class :: struct { using _: Visual_Instance3d_Class }
Decal :: ^Decal_Class
Dir_Access_Class :: struct { using _: Ref_Counted_Class }
Dir_Access :: ^Dir_Access_Class
Directional_Light2d_Class :: struct { using _: Light2d_Class }
Directional_Light2d :: ^Directional_Light2d_Class
Directional_Light3d_Class :: struct { using _: Light3d_Class }
Directional_Light3d :: ^Directional_Light3d_Class
Display_Server_Class :: struct { using _: Object_Class }
Display_Server :: ^Display_Server_Class
Drawable_Texture2d_Class :: struct { using _: Texture2d_Class }
Drawable_Texture2d :: ^Drawable_Texture2d_Class
E_Net_Connection_Class :: struct { using _: Ref_Counted_Class }
E_Net_Connection :: ^E_Net_Connection_Class
E_Net_Multiplayer_Peer_Class :: struct { using _: Multiplayer_Peer_Class }
E_Net_Multiplayer_Peer :: ^E_Net_Multiplayer_Peer_Class
E_Net_Packet_Peer_Class :: struct { using _: Packet_Peer_Class }
E_Net_Packet_Peer :: ^E_Net_Packet_Peer_Class
Editor_Command_Palette_Class :: struct { using _: Confirmation_Dialog_Class }
Editor_Command_Palette :: ^Editor_Command_Palette_Class
Editor_Context_Menu_Plugin_Class :: struct { using _: Ref_Counted_Class }
Editor_Context_Menu_Plugin :: ^Editor_Context_Menu_Plugin_Class
Editor_Debugger_Plugin_Class :: struct { using _: Ref_Counted_Class }
Editor_Debugger_Plugin :: ^Editor_Debugger_Plugin_Class
Editor_Debugger_Session_Class :: struct { using _: Ref_Counted_Class }
Editor_Debugger_Session :: ^Editor_Debugger_Session_Class
Editor_Dock_Class :: struct { using _: Margin_Container_Class }
Editor_Dock :: ^Editor_Dock_Class
Editor_Export_Platform_Class :: struct { using _: Ref_Counted_Class }
Editor_Export_Platform :: ^Editor_Export_Platform_Class
Editor_Export_Platform_Android_Class :: struct { using _: Editor_Export_Platform_Class }
Editor_Export_Platform_Android :: ^Editor_Export_Platform_Android_Class
Editor_Export_Platform_Apple_Embedded_Class :: struct { using _: Editor_Export_Platform_Class }
Editor_Export_Platform_Apple_Embedded :: ^Editor_Export_Platform_Apple_Embedded_Class
Editor_Export_Platform_Extension_Class :: struct { using _: Editor_Export_Platform_Class }
Editor_Export_Platform_Extension :: ^Editor_Export_Platform_Extension_Class
Editor_Export_Platform_Ios_Class :: struct { using _: Editor_Export_Platform_Apple_Embedded_Class }
Editor_Export_Platform_Ios :: ^Editor_Export_Platform_Ios_Class
Editor_Export_Platform_Linux_Bsd_Class :: struct { using _: Editor_Export_Platform_Pc_Class }
Editor_Export_Platform_Linux_Bsd :: ^Editor_Export_Platform_Linux_Bsd_Class
Editor_Export_Platform_Mac_Os_Class :: struct { using _: Editor_Export_Platform_Class }
Editor_Export_Platform_Mac_Os :: ^Editor_Export_Platform_Mac_Os_Class
Editor_Export_Platform_Pc_Class :: struct { using _: Editor_Export_Platform_Class }
Editor_Export_Platform_Pc :: ^Editor_Export_Platform_Pc_Class
Editor_Export_Platform_Vision_Os_Class :: struct { using _: Editor_Export_Platform_Apple_Embedded_Class }
Editor_Export_Platform_Vision_Os :: ^Editor_Export_Platform_Vision_Os_Class
Editor_Export_Platform_Web_Class :: struct { using _: Editor_Export_Platform_Class }
Editor_Export_Platform_Web :: ^Editor_Export_Platform_Web_Class
Editor_Export_Platform_Windows_Class :: struct { using _: Editor_Export_Platform_Pc_Class }
Editor_Export_Platform_Windows :: ^Editor_Export_Platform_Windows_Class
Editor_Export_Plugin_Class :: struct { using _: Ref_Counted_Class }
Editor_Export_Plugin :: ^Editor_Export_Plugin_Class
Editor_Export_Preset_Class :: struct { using _: Ref_Counted_Class }
Editor_Export_Preset :: ^Editor_Export_Preset_Class
Editor_Feature_Profile_Class :: struct { using _: Ref_Counted_Class }
Editor_Feature_Profile :: ^Editor_Feature_Profile_Class
Editor_File_Dialog_Class :: struct { using _: File_Dialog_Class }
Editor_File_Dialog :: ^Editor_File_Dialog_Class
Editor_File_System_Class :: struct { using _: Node_Class }
Editor_File_System :: ^Editor_File_System_Class
Editor_File_System_Directory_Class :: struct { using _: Object_Class }
Editor_File_System_Directory :: ^Editor_File_System_Directory_Class
Editor_File_System_Import_Format_Support_Query_Class :: struct { using _: Ref_Counted_Class }
Editor_File_System_Import_Format_Support_Query :: ^Editor_File_System_Import_Format_Support_Query_Class
Editor_Import_Plugin_Class :: struct { using _: Resource_Importer_Class }
Editor_Import_Plugin :: ^Editor_Import_Plugin_Class
Editor_Inspector_Class :: struct { using _: Scroll_Container_Class }
Editor_Inspector :: ^Editor_Inspector_Class
Editor_Inspector_Plugin_Class :: struct { using _: Ref_Counted_Class }
Editor_Inspector_Plugin :: ^Editor_Inspector_Plugin_Class
Editor_Interface_Class :: struct { using _: Object_Class }
Editor_Interface :: ^Editor_Interface_Class
Editor_Node3d_Gizmo_Class :: struct { using _: Node3d_Gizmo_Class }
Editor_Node3d_Gizmo :: ^Editor_Node3d_Gizmo_Class
Editor_Node3d_Gizmo_Plugin_Class :: struct { using _: Resource_Class }
Editor_Node3d_Gizmo_Plugin :: ^Editor_Node3d_Gizmo_Plugin_Class
Editor_Paths_Class :: struct { using _: Object_Class }
Editor_Paths :: ^Editor_Paths_Class
Editor_Plugin_Class :: struct { using _: Node_Class }
Editor_Plugin :: ^Editor_Plugin_Class
Editor_Property_Class :: struct { using _: Container_Class }
Editor_Property :: ^Editor_Property_Class
Editor_Resource_Conversion_Plugin_Class :: struct { using _: Ref_Counted_Class }
Editor_Resource_Conversion_Plugin :: ^Editor_Resource_Conversion_Plugin_Class
Editor_Resource_Picker_Class :: struct { using _: H_Box_Container_Class }
Editor_Resource_Picker :: ^Editor_Resource_Picker_Class
Editor_Resource_Preview_Class :: struct { using _: Node_Class }
Editor_Resource_Preview :: ^Editor_Resource_Preview_Class
Editor_Resource_Preview_Generator_Class :: struct { using _: Ref_Counted_Class }
Editor_Resource_Preview_Generator :: ^Editor_Resource_Preview_Generator_Class
Editor_Resource_Tooltip_Plugin_Class :: struct { using _: Ref_Counted_Class }
Editor_Resource_Tooltip_Plugin :: ^Editor_Resource_Tooltip_Plugin_Class
Editor_Scene_Format_Importer_Class :: struct { using _: Ref_Counted_Class }
Editor_Scene_Format_Importer :: ^Editor_Scene_Format_Importer_Class
Editor_Scene_Format_Importer_Blend_Class :: struct { using _: Editor_Scene_Format_Importer_Class }
Editor_Scene_Format_Importer_Blend :: ^Editor_Scene_Format_Importer_Blend_Class
Editor_Scene_Format_Importer_Fbx2gltf_Class :: struct { using _: Editor_Scene_Format_Importer_Class }
Editor_Scene_Format_Importer_Fbx2gltf :: ^Editor_Scene_Format_Importer_Fbx2gltf_Class
Editor_Scene_Format_Importer_Gltf_Class :: struct { using _: Editor_Scene_Format_Importer_Class }
Editor_Scene_Format_Importer_Gltf :: ^Editor_Scene_Format_Importer_Gltf_Class
Editor_Scene_Format_Importer_Ufbx_Class :: struct { using _: Editor_Scene_Format_Importer_Class }
Editor_Scene_Format_Importer_Ufbx :: ^Editor_Scene_Format_Importer_Ufbx_Class
Editor_Scene_Post_Import_Class :: struct { using _: Ref_Counted_Class }
Editor_Scene_Post_Import :: ^Editor_Scene_Post_Import_Class
Editor_Scene_Post_Import_Plugin_Class :: struct { using _: Ref_Counted_Class }
Editor_Scene_Post_Import_Plugin :: ^Editor_Scene_Post_Import_Plugin_Class
Editor_Script_Class :: struct { using _: Ref_Counted_Class }
Editor_Script :: ^Editor_Script_Class
Editor_Script_Picker_Class :: struct { using _: Editor_Resource_Picker_Class }
Editor_Script_Picker :: ^Editor_Script_Picker_Class
Editor_Selection_Class :: struct { using _: Object_Class }
Editor_Selection :: ^Editor_Selection_Class
Editor_Settings_Class :: struct { using _: Resource_Class }
Editor_Settings :: ^Editor_Settings_Class
Editor_Spin_Slider_Class :: struct { using _: Range_Class }
Editor_Spin_Slider :: ^Editor_Spin_Slider_Class
Editor_Syntax_Highlighter_Class :: struct { using _: Syntax_Highlighter_Class }
Editor_Syntax_Highlighter :: ^Editor_Syntax_Highlighter_Class
Editor_Toaster_Class :: struct { using _: H_Box_Container_Class }
Editor_Toaster :: ^Editor_Toaster_Class
Editor_Translation_Parser_Plugin_Class :: struct { using _: Ref_Counted_Class }
Editor_Translation_Parser_Plugin :: ^Editor_Translation_Parser_Plugin_Class
Editor_Undo_Redo_Manager_Class :: struct { using _: Object_Class }
Editor_Undo_Redo_Manager :: ^Editor_Undo_Redo_Manager_Class
Editor_Vcs_Interface_Class :: struct { using _: Object_Class }
Editor_Vcs_Interface :: ^Editor_Vcs_Interface_Class
Encoded_Object_As_Id_Class :: struct { using _: Ref_Counted_Class }
Encoded_Object_As_Id :: ^Encoded_Object_As_Id_Class
Engine_Class :: struct { using _: Object_Class }
Engine :: ^Engine_Class
Engine_Debugger_Class :: struct { using _: Object_Class }
Engine_Debugger :: ^Engine_Debugger_Class
Engine_Profiler_Class :: struct { using _: Ref_Counted_Class }
Engine_Profiler :: ^Engine_Profiler_Class
Environment_Class :: struct { using _: Resource_Class }
Environment :: ^Environment_Class
Expression_Class :: struct { using _: Ref_Counted_Class }
Expression :: ^Expression_Class
External_Texture_Class :: struct { using _: Texture2d_Class }
External_Texture :: ^External_Texture_Class
Fabrik3d_Class :: struct { using _: Iterate_Ik3d_Class }
Fabrik3d :: ^Fabrik3d_Class
Fbx_Document_Class :: struct { using _: Gltf_Document_Class }
Fbx_Document :: ^Fbx_Document_Class
Fbx_State_Class :: struct { using _: Gltf_State_Class }
Fbx_State :: ^Fbx_State_Class
Fast_Noise_Lite_Class :: struct { using _: Noise_Class }
Fast_Noise_Lite :: ^Fast_Noise_Lite_Class
File_Access_Class :: struct { using _: Ref_Counted_Class }
File_Access :: ^File_Access_Class
File_Dialog_Class :: struct { using _: Confirmation_Dialog_Class }
File_Dialog :: ^File_Dialog_Class
File_System_Dock_Class :: struct { using _: Editor_Dock_Class }
File_System_Dock :: ^File_System_Dock_Class
Flow_Container_Class :: struct { using _: Container_Class }
Flow_Container :: ^Flow_Container_Class
Fog_Material_Class :: struct { using _: Material_Class }
Fog_Material :: ^Fog_Material_Class
Fog_Volume_Class :: struct { using _: Visual_Instance3d_Class }
Fog_Volume :: ^Fog_Volume_Class
Foldable_Container_Class :: struct { using _: Container_Class }
Foldable_Container :: ^Foldable_Container_Class
Foldable_Group_Class :: struct { using _: Resource_Class }
Foldable_Group :: ^Foldable_Group_Class
Font_Class :: struct { using _: Resource_Class }
Font :: ^Font_Class
Font_File_Class :: struct { using _: Font_Class }
Font_File :: ^Font_File_Class
Font_Variation_Class :: struct { using _: Font_Class }
Font_Variation :: ^Font_Variation_Class
Framebuffer_Cache_Rd_Class :: struct { using _: Object_Class }
Framebuffer_Cache_Rd :: ^Framebuffer_Cache_Rd_Class
Fuzzy_Search_Class :: struct { using _: Ref_Counted_Class }
Fuzzy_Search :: ^Fuzzy_Search_Class
Fuzzy_Search_Match_Class :: struct { using _: Ref_Counted_Class }
Fuzzy_Search_Match :: ^Fuzzy_Search_Match_Class
Gd_Extension_Class :: struct { using _: Resource_Class }
Gd_Extension :: ^Gd_Extension_Class
Gd_Extension_Manager_Class :: struct { using _: Object_Class }
Gd_Extension_Manager :: ^Gd_Extension_Manager_Class
Gd_Script_Class :: struct { using _: Script_Class }
Gd_Script :: ^Gd_Script_Class
Gd_Script_Language_Protocol_Class :: struct { using _: Jsonrpc_Class }
Gd_Script_Language_Protocol :: ^Gd_Script_Language_Protocol_Class
Gd_Script_Syntax_Highlighter_Class :: struct { using _: Editor_Syntax_Highlighter_Class }
Gd_Script_Syntax_Highlighter :: ^Gd_Script_Syntax_Highlighter_Class
Gd_Script_Text_Document_Class :: struct { using _: Ref_Counted_Class }
Gd_Script_Text_Document :: ^Gd_Script_Text_Document_Class
Gd_Script_Workspace_Class :: struct { using _: Ref_Counted_Class }
Gd_Script_Workspace :: ^Gd_Script_Workspace_Class
Gltf_Accessor_Class :: struct { using _: Resource_Class }
Gltf_Accessor :: ^Gltf_Accessor_Class
Gltf_Animation_Class :: struct { using _: Resource_Class }
Gltf_Animation :: ^Gltf_Animation_Class
Gltf_Buffer_View_Class :: struct { using _: Resource_Class }
Gltf_Buffer_View :: ^Gltf_Buffer_View_Class
Gltf_Camera_Class :: struct { using _: Resource_Class }
Gltf_Camera :: ^Gltf_Camera_Class
Gltf_Document_Class :: struct { using _: Resource_Class }
Gltf_Document :: ^Gltf_Document_Class
Gltf_Document_Extension_Class :: struct { using _: Resource_Class }
Gltf_Document_Extension :: ^Gltf_Document_Extension_Class
Gltf_Document_Extension_Convert_Importer_Mesh_Class :: struct { using _: Gltf_Document_Extension_Class }
Gltf_Document_Extension_Convert_Importer_Mesh :: ^Gltf_Document_Extension_Convert_Importer_Mesh_Class
Gltf_Light_Class :: struct { using _: Resource_Class }
Gltf_Light :: ^Gltf_Light_Class
Gltf_Mesh_Class :: struct { using _: Resource_Class }
Gltf_Mesh :: ^Gltf_Mesh_Class
Gltf_Node_Class :: struct { using _: Resource_Class }
Gltf_Node :: ^Gltf_Node_Class
Gltf_Object_Model_Property_Class :: struct { using _: Ref_Counted_Class }
Gltf_Object_Model_Property :: ^Gltf_Object_Model_Property_Class
Gltf_Physics_Body_Class :: struct { using _: Resource_Class }
Gltf_Physics_Body :: ^Gltf_Physics_Body_Class
Gltf_Physics_Shape_Class :: struct { using _: Resource_Class }
Gltf_Physics_Shape :: ^Gltf_Physics_Shape_Class
Gltf_Skeleton_Class :: struct { using _: Resource_Class }
Gltf_Skeleton :: ^Gltf_Skeleton_Class
Gltf_Skin_Class :: struct { using _: Resource_Class }
Gltf_Skin :: ^Gltf_Skin_Class
Gltf_Spec_Gloss_Class :: struct { using _: Resource_Class }
Gltf_Spec_Gloss :: ^Gltf_Spec_Gloss_Class
Gltf_State_Class :: struct { using _: Resource_Class }
Gltf_State :: ^Gltf_State_Class
Gltf_Texture_Class :: struct { using _: Resource_Class }
Gltf_Texture :: ^Gltf_Texture_Class
Gltf_Texture_Sampler_Class :: struct { using _: Resource_Class }
Gltf_Texture_Sampler :: ^Gltf_Texture_Sampler_Class
Gpu_Particles2d_Class :: struct { using _: Node2d_Class }
Gpu_Particles2d :: ^Gpu_Particles2d_Class
Gpu_Particles3d_Class :: struct { using _: Geometry_Instance3d_Class }
Gpu_Particles3d :: ^Gpu_Particles3d_Class
Gpu_Particles_Attractor3d_Class :: struct { using _: Visual_Instance3d_Class }
Gpu_Particles_Attractor3d :: ^Gpu_Particles_Attractor3d_Class
Gpu_Particles_Attractor_Box3d_Class :: struct { using _: Gpu_Particles_Attractor3d_Class }
Gpu_Particles_Attractor_Box3d :: ^Gpu_Particles_Attractor_Box3d_Class
Gpu_Particles_Attractor_Sphere3d_Class :: struct { using _: Gpu_Particles_Attractor3d_Class }
Gpu_Particles_Attractor_Sphere3d :: ^Gpu_Particles_Attractor_Sphere3d_Class
Gpu_Particles_Attractor_Vector_Field3d_Class :: struct { using _: Gpu_Particles_Attractor3d_Class }
Gpu_Particles_Attractor_Vector_Field3d :: ^Gpu_Particles_Attractor_Vector_Field3d_Class
Gpu_Particles_Collision3d_Class :: struct { using _: Visual_Instance3d_Class }
Gpu_Particles_Collision3d :: ^Gpu_Particles_Collision3d_Class
Gpu_Particles_Collision_Box3d_Class :: struct { using _: Gpu_Particles_Collision3d_Class }
Gpu_Particles_Collision_Box3d :: ^Gpu_Particles_Collision_Box3d_Class
Gpu_Particles_Collision_Height_Field3d_Class :: struct { using _: Gpu_Particles_Collision3d_Class }
Gpu_Particles_Collision_Height_Field3d :: ^Gpu_Particles_Collision_Height_Field3d_Class
Gpu_Particles_Collision_Sdf3d_Class :: struct { using _: Gpu_Particles_Collision3d_Class }
Gpu_Particles_Collision_Sdf3d :: ^Gpu_Particles_Collision_Sdf3d_Class
Gpu_Particles_Collision_Sphere3d_Class :: struct { using _: Gpu_Particles_Collision3d_Class }
Gpu_Particles_Collision_Sphere3d :: ^Gpu_Particles_Collision_Sphere3d_Class
Generic6dof_Joint3d_Class :: struct { using _: Joint3d_Class }
Generic6dof_Joint3d :: ^Generic6dof_Joint3d_Class
Geometry2d_Class :: struct { using _: Object_Class }
Geometry2d :: ^Geometry2d_Class
Geometry3d_Class :: struct { using _: Object_Class }
Geometry3d :: ^Geometry3d_Class
Geometry_Instance3d_Class :: struct { using _: Visual_Instance3d_Class }
Geometry_Instance3d :: ^Geometry_Instance3d_Class
Godot_Instance_Class :: struct { using _: Object_Class }
Godot_Instance :: ^Godot_Instance_Class
Gradient_Class :: struct { using _: Resource_Class }
Gradient :: ^Gradient_Class
Gradient_Texture1d_Class :: struct { using _: Texture2d_Class }
Gradient_Texture1d :: ^Gradient_Texture1d_Class
Gradient_Texture2d_Class :: struct { using _: Texture2d_Class }
Gradient_Texture2d :: ^Gradient_Texture2d_Class
Graph_Edit_Class :: struct { using _: Control_Class }
Graph_Edit :: ^Graph_Edit_Class
Graph_Element_Class :: struct { using _: Container_Class }
Graph_Element :: ^Graph_Element_Class
Graph_Frame_Class :: struct { using _: Graph_Element_Class }
Graph_Frame :: ^Graph_Frame_Class
Graph_Node_Class :: struct { using _: Graph_Element_Class }
Graph_Node :: ^Graph_Node_Class
Grid_Container_Class :: struct { using _: Container_Class }
Grid_Container :: ^Grid_Container_Class
Grid_Map_Class :: struct { using _: Node3d_Class }
Grid_Map :: ^Grid_Map_Class
Grid_Map_Editor_Plugin_Class :: struct { using _: Editor_Plugin_Class }
Grid_Map_Editor_Plugin :: ^Grid_Map_Editor_Plugin_Class
Groove_Joint2d_Class :: struct { using _: Joint2d_Class }
Groove_Joint2d :: ^Groove_Joint2d_Class
H_Box_Container_Class :: struct { using _: Box_Container_Class }
H_Box_Container :: ^H_Box_Container_Class
H_Flow_Container_Class :: struct { using _: Flow_Container_Class }
H_Flow_Container :: ^H_Flow_Container_Class
Hmac_Context_Class :: struct { using _: Ref_Counted_Class }
Hmac_Context :: ^Hmac_Context_Class
H_Scroll_Bar_Class :: struct { using _: Scroll_Bar_Class }
H_Scroll_Bar :: ^H_Scroll_Bar_Class
H_Separator_Class :: struct { using _: Separator_Class }
H_Separator :: ^H_Separator_Class
H_Slider_Class :: struct { using _: Slider_Class }
H_Slider :: ^H_Slider_Class
H_Split_Container_Class :: struct { using _: Split_Container_Class }
H_Split_Container :: ^H_Split_Container_Class
Http_Client_Class :: struct { using _: Ref_Counted_Class }
Http_Client :: ^Http_Client_Class
Http_Request_Class :: struct { using _: Node_Class }
Http_Request :: ^Http_Request_Class
Hashing_Context_Class :: struct { using _: Ref_Counted_Class }
Hashing_Context :: ^Hashing_Context_Class
Height_Map_Shape3d_Class :: struct { using _: Shape3d_Class }
Height_Map_Shape3d :: ^Height_Map_Shape3d_Class
Hinge_Joint3d_Class :: struct { using _: Joint3d_Class }
Hinge_Joint3d :: ^Hinge_Joint3d_Class
Ik_Modifier3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Ik_Modifier3d :: ^Ik_Modifier3d_Class
Ip_Class :: struct { using _: Object_Class }
Ip :: ^Ip_Class
Image_Class :: struct { using _: Resource_Class }
Image :: ^Image_Class
Image_Format_Loader_Class :: struct { using _: Ref_Counted_Class }
Image_Format_Loader :: ^Image_Format_Loader_Class
Image_Format_Loader_Extension_Class :: struct { using _: Image_Format_Loader_Class }
Image_Format_Loader_Extension :: ^Image_Format_Loader_Extension_Class
Image_Texture_Class :: struct { using _: Texture2d_Class }
Image_Texture :: ^Image_Texture_Class
Image_Texture3d_Class :: struct { using _: Texture3d_Class }
Image_Texture3d :: ^Image_Texture3d_Class
Image_Texture_Layered_Class :: struct { using _: Texture_Layered_Class }
Image_Texture_Layered :: ^Image_Texture_Layered_Class
Immediate_Mesh_Class :: struct { using _: Mesh_Class }
Immediate_Mesh :: ^Immediate_Mesh_Class
Importer_Mesh_Class :: struct { using _: Resource_Class }
Importer_Mesh :: ^Importer_Mesh_Class
Importer_Mesh_Instance3d_Class :: struct { using _: Node3d_Class }
Importer_Mesh_Instance3d :: ^Importer_Mesh_Instance3d_Class
Input_Class :: struct { using _: Object_Class }
Input :: ^Input_Class
Input_Event_Class :: struct { using _: Resource_Class }
Input_Event :: ^Input_Event_Class
Input_Event_Action_Class :: struct { using _: Input_Event_Class }
Input_Event_Action :: ^Input_Event_Action_Class
Input_Event_From_Window_Class :: struct { using _: Input_Event_Class }
Input_Event_From_Window :: ^Input_Event_From_Window_Class
Input_Event_Gesture_Class :: struct { using _: Input_Event_With_Modifiers_Class }
Input_Event_Gesture :: ^Input_Event_Gesture_Class
Input_Event_Joypad_Button_Class :: struct { using _: Input_Event_Class }
Input_Event_Joypad_Button :: ^Input_Event_Joypad_Button_Class
Input_Event_Joypad_Motion_Class :: struct { using _: Input_Event_Class }
Input_Event_Joypad_Motion :: ^Input_Event_Joypad_Motion_Class
Input_Event_Key_Class :: struct { using _: Input_Event_With_Modifiers_Class }
Input_Event_Key :: ^Input_Event_Key_Class
Input_Event_Midi_Class :: struct { using _: Input_Event_Class }
Input_Event_Midi :: ^Input_Event_Midi_Class
Input_Event_Magnify_Gesture_Class :: struct { using _: Input_Event_Gesture_Class }
Input_Event_Magnify_Gesture :: ^Input_Event_Magnify_Gesture_Class
Input_Event_Mouse_Class :: struct { using _: Input_Event_With_Modifiers_Class }
Input_Event_Mouse :: ^Input_Event_Mouse_Class
Input_Event_Mouse_Button_Class :: struct { using _: Input_Event_Mouse_Class }
Input_Event_Mouse_Button :: ^Input_Event_Mouse_Button_Class
Input_Event_Mouse_Motion_Class :: struct { using _: Input_Event_Mouse_Class }
Input_Event_Mouse_Motion :: ^Input_Event_Mouse_Motion_Class
Input_Event_Pan_Gesture_Class :: struct { using _: Input_Event_Gesture_Class }
Input_Event_Pan_Gesture :: ^Input_Event_Pan_Gesture_Class
Input_Event_Screen_Drag_Class :: struct { using _: Input_Event_From_Window_Class }
Input_Event_Screen_Drag :: ^Input_Event_Screen_Drag_Class
Input_Event_Screen_Touch_Class :: struct { using _: Input_Event_From_Window_Class }
Input_Event_Screen_Touch :: ^Input_Event_Screen_Touch_Class
Input_Event_Shortcut_Class :: struct { using _: Input_Event_Class }
Input_Event_Shortcut :: ^Input_Event_Shortcut_Class
Input_Event_With_Modifiers_Class :: struct { using _: Input_Event_From_Window_Class }
Input_Event_With_Modifiers :: ^Input_Event_With_Modifiers_Class
Input_Map_Class :: struct { using _: Object_Class }
Input_Map :: ^Input_Map_Class
Instance_Placeholder_Class :: struct { using _: Node_Class }
Instance_Placeholder :: ^Instance_Placeholder_Class
Interval_Tweener_Class :: struct { using _: Tweener_Class }
Interval_Tweener :: ^Interval_Tweener_Class
Item_List_Class :: struct { using _: Control_Class }
Item_List :: ^Item_List_Class
Iterate_Ik3d_Class :: struct { using _: Chain_Ik3d_Class }
Iterate_Ik3d :: ^Iterate_Ik3d_Class
Jni_Singleton_Class :: struct { using _: Object_Class }
Jni_Singleton :: ^Jni_Singleton_Class
Json_Class :: struct { using _: Resource_Class }
Json :: ^Json_Class
Jsonrpc_Class :: struct { using _: Object_Class }
Jsonrpc :: ^Jsonrpc_Class
Jacobian_Ik3d_Class :: struct { using _: Iterate_Ik3d_Class }
Jacobian_Ik3d :: ^Jacobian_Ik3d_Class
Java_Class_Class :: struct { using _: Ref_Counted_Class }
Java_Class :: ^Java_Class_Class
Java_Class_Wrapper_Class :: struct { using _: Object_Class }
Java_Class_Wrapper :: ^Java_Class_Wrapper_Class
Java_Object_Class :: struct { using _: Ref_Counted_Class }
Java_Object :: ^Java_Object_Class
Java_Script_Bridge_Class :: struct { using _: Object_Class }
Java_Script_Bridge :: ^Java_Script_Bridge_Class
Java_Script_Object_Class :: struct { using _: Ref_Counted_Class }
Java_Script_Object :: ^Java_Script_Object_Class
Joint2d_Class :: struct { using _: Node2d_Class }
Joint2d :: ^Joint2d_Class
Joint3d_Class :: struct { using _: Node3d_Class }
Joint3d :: ^Joint3d_Class
Joint_Limitation3d_Class :: struct { using _: Resource_Class }
Joint_Limitation3d :: ^Joint_Limitation3d_Class
Joint_Limitation_Cone3d_Class :: struct { using _: Joint_Limitation3d_Class }
Joint_Limitation_Cone3d :: ^Joint_Limitation_Cone3d_Class
Kinematic_Collision2d_Class :: struct { using _: Ref_Counted_Class }
Kinematic_Collision2d :: ^Kinematic_Collision2d_Class
Kinematic_Collision3d_Class :: struct { using _: Ref_Counted_Class }
Kinematic_Collision3d :: ^Kinematic_Collision3d_Class
Label_Class :: struct { using _: Control_Class }
Label :: ^Label_Class
Label3d_Class :: struct { using _: Geometry_Instance3d_Class }
Label3d :: ^Label3d_Class
Label_Settings_Class :: struct { using _: Resource_Class }
Label_Settings :: ^Label_Settings_Class
Light2d_Class :: struct { using _: Node2d_Class }
Light2d :: ^Light2d_Class
Light3d_Class :: struct { using _: Visual_Instance3d_Class }
Light3d :: ^Light3d_Class
Light_Occluder2d_Class :: struct { using _: Node2d_Class }
Light_Occluder2d :: ^Light_Occluder2d_Class
Lightmap_Gi_Class :: struct { using _: Visual_Instance3d_Class }
Lightmap_Gi :: ^Lightmap_Gi_Class
Lightmap_Gi_Data_Class :: struct { using _: Resource_Class }
Lightmap_Gi_Data :: ^Lightmap_Gi_Data_Class
Lightmap_Probe_Class :: struct { using _: Node3d_Class }
Lightmap_Probe :: ^Lightmap_Probe_Class
Lightmapper_Class :: struct { using _: Ref_Counted_Class }
Lightmapper :: ^Lightmapper_Class
Lightmapper_Rd_Class :: struct { using _: Lightmapper_Class }
Lightmapper_Rd :: ^Lightmapper_Rd_Class
Limit_Angular_Velocity_Modifier3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Limit_Angular_Velocity_Modifier3d :: ^Limit_Angular_Velocity_Modifier3d_Class
Line2d_Class :: struct { using _: Node2d_Class }
Line2d :: ^Line2d_Class
Line_Base3d_Class :: struct { using _: Geometry_Instance3d_Class }
Line_Base3d :: ^Line_Base3d_Class
Line_Edit_Class :: struct { using _: Control_Class }
Line_Edit :: ^Line_Edit_Class
Link_Button_Class :: struct { using _: Base_Button_Class }
Link_Button :: ^Link_Button_Class
Logger_Class :: struct { using _: Ref_Counted_Class }
Logger :: ^Logger_Class
Look_At_Modifier3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Look_At_Modifier3d :: ^Look_At_Modifier3d_Class
Main_Loop_Class :: struct { using _: Object_Class }
Main_Loop :: ^Main_Loop_Class
Margin_Container_Class :: struct { using _: Container_Class }
Margin_Container :: ^Margin_Container_Class
Marker2d_Class :: struct { using _: Node2d_Class }
Marker2d :: ^Marker2d_Class
Marker3d_Class :: struct { using _: Node3d_Class }
Marker3d :: ^Marker3d_Class
Marshalls_Class :: struct { using _: Object_Class }
Marshalls :: ^Marshalls_Class
Material_Class :: struct { using _: Resource_Class }
Material :: ^Material_Class
Menu_Bar_Class :: struct { using _: Control_Class }
Menu_Bar :: ^Menu_Bar_Class
Menu_Button_Class :: struct { using _: Button_Class }
Menu_Button :: ^Menu_Button_Class
Mesh_Class :: struct { using _: Resource_Class }
Mesh :: ^Mesh_Class
Mesh_Convex_Decomposition_Settings_Class :: struct { using _: Ref_Counted_Class }
Mesh_Convex_Decomposition_Settings :: ^Mesh_Convex_Decomposition_Settings_Class
Mesh_Data_Tool_Class :: struct { using _: Ref_Counted_Class }
Mesh_Data_Tool :: ^Mesh_Data_Tool_Class
Mesh_Instance2d_Class :: struct { using _: Node2d_Class }
Mesh_Instance2d :: ^Mesh_Instance2d_Class
Mesh_Instance3d_Class :: struct { using _: Geometry_Instance3d_Class }
Mesh_Instance3d :: ^Mesh_Instance3d_Class
Mesh_Library_Class :: struct { using _: Resource_Class }
Mesh_Library :: ^Mesh_Library_Class
Mesh_Texture_Class :: struct { using _: Texture2d_Class }
Mesh_Texture :: ^Mesh_Texture_Class
Method_Tweener_Class :: struct { using _: Tweener_Class }
Method_Tweener :: ^Method_Tweener_Class
Missing_Node_Class :: struct { using _: Node_Class }
Missing_Node :: ^Missing_Node_Class
Missing_Resource_Class :: struct { using _: Resource_Class }
Missing_Resource :: ^Missing_Resource_Class
Mobile_Vr_Interface_Class :: struct { using _: Xr_Interface_Class }
Mobile_Vr_Interface :: ^Mobile_Vr_Interface_Class
Modifier_Bone_Target3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Modifier_Bone_Target3d :: ^Modifier_Bone_Target3d_Class
Movie_Writer_Class :: struct { using _: Object_Class }
Movie_Writer :: ^Movie_Writer_Class
Multi_Mesh_Class :: struct { using _: Resource_Class }
Multi_Mesh :: ^Multi_Mesh_Class
Multi_Mesh_Instance2d_Class :: struct { using _: Node2d_Class }
Multi_Mesh_Instance2d :: ^Multi_Mesh_Instance2d_Class
Multi_Mesh_Instance3d_Class :: struct { using _: Geometry_Instance3d_Class }
Multi_Mesh_Instance3d :: ^Multi_Mesh_Instance3d_Class
Multiplayer_Api_Class :: struct { using _: Ref_Counted_Class }
Multiplayer_Api :: ^Multiplayer_Api_Class
Multiplayer_Api_Extension_Class :: struct { using _: Multiplayer_Api_Class }
Multiplayer_Api_Extension :: ^Multiplayer_Api_Extension_Class
Multiplayer_Peer_Class :: struct { using _: Packet_Peer_Class }
Multiplayer_Peer :: ^Multiplayer_Peer_Class
Multiplayer_Peer_Extension_Class :: struct { using _: Multiplayer_Peer_Class }
Multiplayer_Peer_Extension :: ^Multiplayer_Peer_Extension_Class
Multiplayer_Spawner_Class :: struct { using _: Node_Class }
Multiplayer_Spawner :: ^Multiplayer_Spawner_Class
Multiplayer_Synchronizer_Class :: struct { using _: Node_Class }
Multiplayer_Synchronizer :: ^Multiplayer_Synchronizer_Class
Mutex_Class :: struct { using _: Ref_Counted_Class }
Mutex :: ^Mutex_Class
Native_Menu_Class :: struct { using _: Object_Class }
Native_Menu :: ^Native_Menu_Class
Navigation_Agent2d_Class :: struct { using _: Node_Class }
Navigation_Agent2d :: ^Navigation_Agent2d_Class
Navigation_Agent3d_Class :: struct { using _: Node_Class }
Navigation_Agent3d :: ^Navigation_Agent3d_Class
Navigation_Link2d_Class :: struct { using _: Node2d_Class }
Navigation_Link2d :: ^Navigation_Link2d_Class
Navigation_Link3d_Class :: struct { using _: Node3d_Class }
Navigation_Link3d :: ^Navigation_Link3d_Class
Navigation_Mesh_Class :: struct { using _: Resource_Class }
Navigation_Mesh :: ^Navigation_Mesh_Class
Navigation_Mesh_Generator_Class :: struct { using _: Object_Class }
Navigation_Mesh_Generator :: ^Navigation_Mesh_Generator_Class
Navigation_Mesh_Source_Geometry_Data2d_Class :: struct { using _: Resource_Class }
Navigation_Mesh_Source_Geometry_Data2d :: ^Navigation_Mesh_Source_Geometry_Data2d_Class
Navigation_Mesh_Source_Geometry_Data3d_Class :: struct { using _: Resource_Class }
Navigation_Mesh_Source_Geometry_Data3d :: ^Navigation_Mesh_Source_Geometry_Data3d_Class
Navigation_Obstacle2d_Class :: struct { using _: Node2d_Class }
Navigation_Obstacle2d :: ^Navigation_Obstacle2d_Class
Navigation_Obstacle3d_Class :: struct { using _: Node3d_Class }
Navigation_Obstacle3d :: ^Navigation_Obstacle3d_Class
Navigation_Path_Query_Parameters2d_Class :: struct { using _: Ref_Counted_Class }
Navigation_Path_Query_Parameters2d :: ^Navigation_Path_Query_Parameters2d_Class
Navigation_Path_Query_Parameters3d_Class :: struct { using _: Ref_Counted_Class }
Navigation_Path_Query_Parameters3d :: ^Navigation_Path_Query_Parameters3d_Class
Navigation_Path_Query_Result2d_Class :: struct { using _: Ref_Counted_Class }
Navigation_Path_Query_Result2d :: ^Navigation_Path_Query_Result2d_Class
Navigation_Path_Query_Result3d_Class :: struct { using _: Ref_Counted_Class }
Navigation_Path_Query_Result3d :: ^Navigation_Path_Query_Result3d_Class
Navigation_Polygon_Class :: struct { using _: Resource_Class }
Navigation_Polygon :: ^Navigation_Polygon_Class
Navigation_Region2d_Class :: struct { using _: Node2d_Class }
Navigation_Region2d :: ^Navigation_Region2d_Class
Navigation_Region3d_Class :: struct { using _: Node3d_Class }
Navigation_Region3d :: ^Navigation_Region3d_Class
Navigation_Server2d_Class :: struct { using _: Object_Class }
Navigation_Server2d :: ^Navigation_Server2d_Class
Navigation_Server2d_Manager_Class :: struct { using _: Object_Class }
Navigation_Server2d_Manager :: ^Navigation_Server2d_Manager_Class
Navigation_Server3d_Class :: struct { using _: Object_Class }
Navigation_Server3d :: ^Navigation_Server3d_Class
Navigation_Server3d_Manager_Class :: struct { using _: Object_Class }
Navigation_Server3d_Manager :: ^Navigation_Server3d_Manager_Class
Nine_Patch_Rect_Class :: struct { using _: Control_Class }
Nine_Patch_Rect :: ^Nine_Patch_Rect_Class
Node_Class :: struct { using _: Object_Class }
Node :: ^Node_Class
Node2d_Class :: struct { using _: Canvas_Item_Class }
Node2d :: ^Node2d_Class
Node3d_Class :: struct { using _: Node_Class }
Node3d :: ^Node3d_Class
Node3d_Gizmo_Class :: struct { using _: Ref_Counted_Class }
Node3d_Gizmo :: ^Node3d_Gizmo_Class
Noise_Class :: struct { using _: Resource_Class }
Noise :: ^Noise_Class
Noise_Texture2d_Class :: struct { using _: Texture2d_Class }
Noise_Texture2d :: ^Noise_Texture2d_Class
Noise_Texture3d_Class :: struct { using _: Texture3d_Class }
Noise_Texture3d :: ^Noise_Texture3d_Class
Orm_Material3d_Class :: struct { using _: Base_Material3d_Class }
Orm_Material3d :: ^Orm_Material3d_Class
Os_Class :: struct { using _: Object_Class }
Os :: ^Os_Class
Occluder3d_Class :: struct { using _: Resource_Class }
Occluder3d :: ^Occluder3d_Class
Occluder_Instance3d_Class :: struct { using _: Visual_Instance3d_Class }
Occluder_Instance3d :: ^Occluder_Instance3d_Class
Occluder_Polygon2d_Class :: struct { using _: Resource_Class }
Occluder_Polygon2d :: ^Occluder_Polygon2d_Class
Offline_Multiplayer_Peer_Class :: struct { using _: Multiplayer_Peer_Class }
Offline_Multiplayer_Peer :: ^Offline_Multiplayer_Peer_Class
Ogg_Packet_Sequence_Class :: struct { using _: Resource_Class }
Ogg_Packet_Sequence :: ^Ogg_Packet_Sequence_Class
Ogg_Packet_Sequence_Playback_Class :: struct { using _: Ref_Counted_Class }
Ogg_Packet_Sequence_Playback :: ^Ogg_Packet_Sequence_Playback_Class
Omni_Light3d_Class :: struct { using _: Light3d_Class }
Omni_Light3d :: ^Omni_Light3d_Class
Open_Xrapi_Extension_Class :: struct { using _: Ref_Counted_Class }
Open_Xrapi_Extension :: ^Open_Xrapi_Extension_Class
Open_Xr_Action_Class :: struct { using _: Resource_Class }
Open_Xr_Action :: ^Open_Xr_Action_Class
Open_Xr_Action_Binding_Modifier_Class :: struct { using _: Open_Xr_Binding_Modifier_Class }
Open_Xr_Action_Binding_Modifier :: ^Open_Xr_Action_Binding_Modifier_Class
Open_Xr_Action_Map_Class :: struct { using _: Resource_Class }
Open_Xr_Action_Map :: ^Open_Xr_Action_Map_Class
Open_Xr_Action_Set_Class :: struct { using _: Resource_Class }
Open_Xr_Action_Set :: ^Open_Xr_Action_Set_Class
Open_Xr_Analog_Threshold_Modifier_Class :: struct { using _: Open_Xr_Action_Binding_Modifier_Class }
Open_Xr_Analog_Threshold_Modifier :: ^Open_Xr_Analog_Threshold_Modifier_Class
Open_Xr_Anchor_Tracker_Class :: struct { using _: Open_Xr_Spatial_Entity_Tracker_Class }
Open_Xr_Anchor_Tracker :: ^Open_Xr_Anchor_Tracker_Class
Open_Xr_Android_Thread_Settings_Extension_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Android_Thread_Settings_Extension :: ^Open_Xr_Android_Thread_Settings_Extension_Class
Open_Xr_Binding_Modifier_Class :: struct { using _: Resource_Class }
Open_Xr_Binding_Modifier :: ^Open_Xr_Binding_Modifier_Class
Open_Xr_Binding_Modifier_Editor_Class :: struct { using _: Panel_Container_Class }
Open_Xr_Binding_Modifier_Editor :: ^Open_Xr_Binding_Modifier_Editor_Class
Open_Xr_Composition_Layer_Class :: struct { using _: Node3d_Class }
Open_Xr_Composition_Layer :: ^Open_Xr_Composition_Layer_Class
Open_Xr_Composition_Layer_Cylinder_Class :: struct { using _: Open_Xr_Composition_Layer_Class }
Open_Xr_Composition_Layer_Cylinder :: ^Open_Xr_Composition_Layer_Cylinder_Class
Open_Xr_Composition_Layer_Equirect_Class :: struct { using _: Open_Xr_Composition_Layer_Class }
Open_Xr_Composition_Layer_Equirect :: ^Open_Xr_Composition_Layer_Equirect_Class
Open_Xr_Composition_Layer_Quad_Class :: struct { using _: Open_Xr_Composition_Layer_Class }
Open_Xr_Composition_Layer_Quad :: ^Open_Xr_Composition_Layer_Quad_Class
Open_Xr_Dpad_Binding_Modifier_Class :: struct { using _: Open_Xrip_Binding_Modifier_Class }
Open_Xr_Dpad_Binding_Modifier :: ^Open_Xr_Dpad_Binding_Modifier_Class
Open_Xr_Extension_Wrapper_Class :: struct { using _: Object_Class }
Open_Xr_Extension_Wrapper :: ^Open_Xr_Extension_Wrapper_Class
Open_Xr_Extension_Wrapper_Extension_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Extension_Wrapper_Extension :: ^Open_Xr_Extension_Wrapper_Extension_Class
Open_Xr_Foveated_Inset_Viewport_Class :: struct { using _: Sub_Viewport_Class }
Open_Xr_Foveated_Inset_Viewport :: ^Open_Xr_Foveated_Inset_Viewport_Class
Open_Xr_Frame_Synthesis_Extension_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Frame_Synthesis_Extension :: ^Open_Xr_Frame_Synthesis_Extension_Class
Open_Xr_Future_Extension_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Future_Extension :: ^Open_Xr_Future_Extension_Class
Open_Xr_Future_Result_Class :: struct { using _: Ref_Counted_Class }
Open_Xr_Future_Result :: ^Open_Xr_Future_Result_Class
Open_Xr_Hand_Class :: struct { using _: Node3d_Class }
Open_Xr_Hand :: ^Open_Xr_Hand_Class
Open_Xr_Haptic_Base_Class :: struct { using _: Resource_Class }
Open_Xr_Haptic_Base :: ^Open_Xr_Haptic_Base_Class
Open_Xr_Haptic_Vibration_Class :: struct { using _: Open_Xr_Haptic_Base_Class }
Open_Xr_Haptic_Vibration :: ^Open_Xr_Haptic_Vibration_Class
Open_Xrip_Binding_Class :: struct { using _: Resource_Class }
Open_Xrip_Binding :: ^Open_Xrip_Binding_Class
Open_Xrip_Binding_Modifier_Class :: struct { using _: Open_Xr_Binding_Modifier_Class }
Open_Xrip_Binding_Modifier :: ^Open_Xrip_Binding_Modifier_Class
Open_Xr_Interaction_Profile_Class :: struct { using _: Resource_Class }
Open_Xr_Interaction_Profile :: ^Open_Xr_Interaction_Profile_Class
Open_Xr_Interaction_Profile_Editor_Class :: struct { using _: Open_Xr_Interaction_Profile_Editor_Base_Class }
Open_Xr_Interaction_Profile_Editor :: ^Open_Xr_Interaction_Profile_Editor_Class
Open_Xr_Interaction_Profile_Editor_Base_Class :: struct { using _: H_Box_Container_Class }
Open_Xr_Interaction_Profile_Editor_Base :: ^Open_Xr_Interaction_Profile_Editor_Base_Class
Open_Xr_Interaction_Profile_Metadata_Class :: struct { using _: Object_Class }
Open_Xr_Interaction_Profile_Metadata :: ^Open_Xr_Interaction_Profile_Metadata_Class
Open_Xr_Interface_Class :: struct { using _: Xr_Interface_Class }
Open_Xr_Interface :: ^Open_Xr_Interface_Class
Open_Xr_Marker_Tracker_Class :: struct { using _: Open_Xr_Spatial_Entity_Tracker_Class }
Open_Xr_Marker_Tracker :: ^Open_Xr_Marker_Tracker_Class
Open_Xr_Plane_Tracker_Class :: struct { using _: Open_Xr_Spatial_Entity_Tracker_Class }
Open_Xr_Plane_Tracker :: ^Open_Xr_Plane_Tracker_Class
Open_Xr_Render_Model_Class :: struct { using _: Node3d_Class }
Open_Xr_Render_Model :: ^Open_Xr_Render_Model_Class
Open_Xr_Render_Model_Extension_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Render_Model_Extension :: ^Open_Xr_Render_Model_Extension_Class
Open_Xr_Render_Model_Manager_Class :: struct { using _: Node3d_Class }
Open_Xr_Render_Model_Manager :: ^Open_Xr_Render_Model_Manager_Class
Open_Xr_Spatial_Anchor_Capability_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Spatial_Anchor_Capability :: ^Open_Xr_Spatial_Anchor_Capability_Class
Open_Xr_Spatial_Capability_Configuration_Anchor_Class :: struct { using _: Open_Xr_Spatial_Capability_Configuration_Base_Header_Class }
Open_Xr_Spatial_Capability_Configuration_Anchor :: ^Open_Xr_Spatial_Capability_Configuration_Anchor_Class
Open_Xr_Spatial_Capability_Configuration_April_Tag_Class :: struct { using _: Open_Xr_Spatial_Capability_Configuration_Base_Header_Class }
Open_Xr_Spatial_Capability_Configuration_April_Tag :: ^Open_Xr_Spatial_Capability_Configuration_April_Tag_Class
Open_Xr_Spatial_Capability_Configuration_Aruco_Class :: struct { using _: Open_Xr_Spatial_Capability_Configuration_Base_Header_Class }
Open_Xr_Spatial_Capability_Configuration_Aruco :: ^Open_Xr_Spatial_Capability_Configuration_Aruco_Class
Open_Xr_Spatial_Capability_Configuration_Base_Header_Class :: struct { using _: Ref_Counted_Class }
Open_Xr_Spatial_Capability_Configuration_Base_Header :: ^Open_Xr_Spatial_Capability_Configuration_Base_Header_Class
Open_Xr_Spatial_Capability_Configuration_Micro_Qr_Code_Class :: struct { using _: Open_Xr_Spatial_Capability_Configuration_Base_Header_Class }
Open_Xr_Spatial_Capability_Configuration_Micro_Qr_Code :: ^Open_Xr_Spatial_Capability_Configuration_Micro_Qr_Code_Class
Open_Xr_Spatial_Capability_Configuration_Plane_Tracking_Class :: struct { using _: Open_Xr_Spatial_Capability_Configuration_Base_Header_Class }
Open_Xr_Spatial_Capability_Configuration_Plane_Tracking :: ^Open_Xr_Spatial_Capability_Configuration_Plane_Tracking_Class
Open_Xr_Spatial_Capability_Configuration_Qr_Code_Class :: struct { using _: Open_Xr_Spatial_Capability_Configuration_Base_Header_Class }
Open_Xr_Spatial_Capability_Configuration_Qr_Code :: ^Open_Xr_Spatial_Capability_Configuration_Qr_Code_Class
Open_Xr_Spatial_Component_Anchor_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Anchor_List :: ^Open_Xr_Spatial_Component_Anchor_List_Class
Open_Xr_Spatial_Component_Bounded2d_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Bounded2d_List :: ^Open_Xr_Spatial_Component_Bounded2d_List_Class
Open_Xr_Spatial_Component_Bounded3d_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Bounded3d_List :: ^Open_Xr_Spatial_Component_Bounded3d_List_Class
Open_Xr_Spatial_Component_Data_Class :: struct { using _: Ref_Counted_Class }
Open_Xr_Spatial_Component_Data :: ^Open_Xr_Spatial_Component_Data_Class
Open_Xr_Spatial_Component_Marker_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Marker_List :: ^Open_Xr_Spatial_Component_Marker_List_Class
Open_Xr_Spatial_Component_Mesh2d_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Mesh2d_List :: ^Open_Xr_Spatial_Component_Mesh2d_List_Class
Open_Xr_Spatial_Component_Mesh3d_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Mesh3d_List :: ^Open_Xr_Spatial_Component_Mesh3d_List_Class
Open_Xr_Spatial_Component_Parent_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Parent_List :: ^Open_Xr_Spatial_Component_Parent_List_Class
Open_Xr_Spatial_Component_Persistence_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Persistence_List :: ^Open_Xr_Spatial_Component_Persistence_List_Class
Open_Xr_Spatial_Component_Plane_Alignment_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Plane_Alignment_List :: ^Open_Xr_Spatial_Component_Plane_Alignment_List_Class
Open_Xr_Spatial_Component_Plane_Semantic_Label_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Plane_Semantic_Label_List :: ^Open_Xr_Spatial_Component_Plane_Semantic_Label_List_Class
Open_Xr_Spatial_Component_Polygon2d_List_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Component_Polygon2d_List :: ^Open_Xr_Spatial_Component_Polygon2d_List_Class
Open_Xr_Spatial_Container_Extension_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Spatial_Container_Extension :: ^Open_Xr_Spatial_Container_Extension_Class
Open_Xr_Spatial_Container_Self_Rendering_Extension_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Spatial_Container_Self_Rendering_Extension :: ^Open_Xr_Spatial_Container_Self_Rendering_Extension_Class
Open_Xr_Spatial_Container_State_Class :: struct { using _: Ref_Counted_Class }
Open_Xr_Spatial_Container_State :: ^Open_Xr_Spatial_Container_State_Class
Open_Xr_Spatial_Context_Persistence_Config_Class :: struct { using _: Open_Xr_Structure_Base_Class }
Open_Xr_Spatial_Context_Persistence_Config :: ^Open_Xr_Spatial_Context_Persistence_Config_Class
Open_Xr_Spatial_Entity_Extension_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Spatial_Entity_Extension :: ^Open_Xr_Spatial_Entity_Extension_Class
Open_Xr_Spatial_Entity_Tracker_Class :: struct { using _: Xr_Positional_Tracker_Class }
Open_Xr_Spatial_Entity_Tracker :: ^Open_Xr_Spatial_Entity_Tracker_Class
Open_Xr_Spatial_Marker_Tracking_Capability_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Spatial_Marker_Tracking_Capability :: ^Open_Xr_Spatial_Marker_Tracking_Capability_Class
Open_Xr_Spatial_Plane_Tracking_Capability_Class :: struct { using _: Open_Xr_Extension_Wrapper_Class }
Open_Xr_Spatial_Plane_Tracking_Capability :: ^Open_Xr_Spatial_Plane_Tracking_Capability_Class
Open_Xr_Spatial_Query_Result_Data_Class :: struct { using _: Open_Xr_Spatial_Component_Data_Class }
Open_Xr_Spatial_Query_Result_Data :: ^Open_Xr_Spatial_Query_Result_Data_Class
Open_Xr_Structure_Base_Class :: struct { using _: Ref_Counted_Class }
Open_Xr_Structure_Base :: ^Open_Xr_Structure_Base_Class
Open_Xr_Visibility_Mask_Class :: struct { using _: Visual_Instance3d_Class }
Open_Xr_Visibility_Mask :: ^Open_Xr_Visibility_Mask_Class
Optimized_Translation_Class :: struct { using _: Translation_Class }
Optimized_Translation :: ^Optimized_Translation_Class
Option_Button_Class :: struct { using _: Button_Class }
Option_Button :: ^Option_Button_Class
Pck_Packer_Class :: struct { using _: Ref_Counted_Class }
Pck_Packer :: ^Pck_Packer_Class
Packed_Data_Container_Class :: struct { using _: Resource_Class }
Packed_Data_Container :: ^Packed_Data_Container_Class
Packed_Data_Container_Ref_Class :: struct { using _: Ref_Counted_Class }
Packed_Data_Container_Ref :: ^Packed_Data_Container_Ref_Class
Packed_Scene_Class :: struct { using _: Resource_Class }
Packed_Scene :: ^Packed_Scene_Class
Packet_Peer_Class :: struct { using _: Ref_Counted_Class }
Packet_Peer :: ^Packet_Peer_Class
Packet_Peer_Dtls_Class :: struct { using _: Packet_Peer_Class }
Packet_Peer_Dtls :: ^Packet_Peer_Dtls_Class
Packet_Peer_Extension_Class :: struct { using _: Packet_Peer_Class }
Packet_Peer_Extension :: ^Packet_Peer_Extension_Class
Packet_Peer_Stream_Class :: struct { using _: Packet_Peer_Class }
Packet_Peer_Stream :: ^Packet_Peer_Stream_Class
Packet_Peer_Udp_Class :: struct { using _: Packet_Peer_Class }
Packet_Peer_Udp :: ^Packet_Peer_Udp_Class
Panel_Class :: struct { using _: Control_Class }
Panel :: ^Panel_Class
Panel_Container_Class :: struct { using _: Container_Class }
Panel_Container :: ^Panel_Container_Class
Panorama_Sky_Material_Class :: struct { using _: Material_Class }
Panorama_Sky_Material :: ^Panorama_Sky_Material_Class
Parallax2d_Class :: struct { using _: Node2d_Class }
Parallax2d :: ^Parallax2d_Class
Parallax_Background_Class :: struct { using _: Canvas_Layer_Class }
Parallax_Background :: ^Parallax_Background_Class
Parallax_Layer_Class :: struct { using _: Node2d_Class }
Parallax_Layer :: ^Parallax_Layer_Class
Particle_Process_Material_Class :: struct { using _: Material_Class }
Particle_Process_Material :: ^Particle_Process_Material_Class
Path2d_Class :: struct { using _: Node2d_Class }
Path2d :: ^Path2d_Class
Path3d_Class :: struct { using _: Node3d_Class }
Path3d :: ^Path3d_Class
Path_Follow2d_Class :: struct { using _: Node2d_Class }
Path_Follow2d :: ^Path_Follow2d_Class
Path_Follow3d_Class :: struct { using _: Node3d_Class }
Path_Follow3d :: ^Path_Follow3d_Class
Performance_Class :: struct { using _: Object_Class }
Performance :: ^Performance_Class
Physical_Bone2d_Class :: struct { using _: Rigid_Body2d_Class }
Physical_Bone2d :: ^Physical_Bone2d_Class
Physical_Bone3d_Class :: struct { using _: Physics_Body3d_Class }
Physical_Bone3d :: ^Physical_Bone3d_Class
Physical_Bone_Simulator3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Physical_Bone_Simulator3d :: ^Physical_Bone_Simulator3d_Class
Physical_Sky_Material_Class :: struct { using _: Material_Class }
Physical_Sky_Material :: ^Physical_Sky_Material_Class
Physics_Body2d_Class :: struct { using _: Collision_Object2d_Class }
Physics_Body2d :: ^Physics_Body2d_Class
Physics_Body3d_Class :: struct { using _: Collision_Object3d_Class }
Physics_Body3d :: ^Physics_Body3d_Class
Physics_Cast_Motion_Result2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Cast_Motion_Result2d :: ^Physics_Cast_Motion_Result2d_Class
Physics_Cast_Motion_Result3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Cast_Motion_Result3d :: ^Physics_Cast_Motion_Result3d_Class
Physics_Collide_Shape_Result2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Collide_Shape_Result2d :: ^Physics_Collide_Shape_Result2d_Class
Physics_Collide_Shape_Result3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Collide_Shape_Result3d :: ^Physics_Collide_Shape_Result3d_Class
Physics_Direct_Body_State2d_Class :: struct { using _: Object_Class }
Physics_Direct_Body_State2d :: ^Physics_Direct_Body_State2d_Class
Physics_Direct_Body_State2d_Extension_Class :: struct { using _: Physics_Direct_Body_State2d_Class }
Physics_Direct_Body_State2d_Extension :: ^Physics_Direct_Body_State2d_Extension_Class
Physics_Direct_Body_State3d_Class :: struct { using _: Object_Class }
Physics_Direct_Body_State3d :: ^Physics_Direct_Body_State3d_Class
Physics_Direct_Body_State3d_Extension_Class :: struct { using _: Physics_Direct_Body_State3d_Class }
Physics_Direct_Body_State3d_Extension :: ^Physics_Direct_Body_State3d_Extension_Class
Physics_Direct_Space_State2d_Class :: struct { using _: Object_Class }
Physics_Direct_Space_State2d :: ^Physics_Direct_Space_State2d_Class
Physics_Direct_Space_State2d_Extension_Class :: struct { using _: Physics_Direct_Space_State2d_Class }
Physics_Direct_Space_State2d_Extension :: ^Physics_Direct_Space_State2d_Extension_Class
Physics_Direct_Space_State3d_Class :: struct { using _: Object_Class }
Physics_Direct_Space_State3d :: ^Physics_Direct_Space_State3d_Class
Physics_Direct_Space_State3d_Extension_Class :: struct { using _: Physics_Direct_Space_State3d_Class }
Physics_Direct_Space_State3d_Extension :: ^Physics_Direct_Space_State3d_Extension_Class
Physics_Get_Rest_Info_Result2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Get_Rest_Info_Result2d :: ^Physics_Get_Rest_Info_Result2d_Class
Physics_Get_Rest_Info_Result3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Get_Rest_Info_Result3d :: ^Physics_Get_Rest_Info_Result3d_Class
Physics_Intersect_Point_Result2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Intersect_Point_Result2d :: ^Physics_Intersect_Point_Result2d_Class
Physics_Intersect_Point_Result3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Intersect_Point_Result3d :: ^Physics_Intersect_Point_Result3d_Class
Physics_Intersect_Ray_Result2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Intersect_Ray_Result2d :: ^Physics_Intersect_Ray_Result2d_Class
Physics_Intersect_Ray_Result3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Intersect_Ray_Result3d :: ^Physics_Intersect_Ray_Result3d_Class
Physics_Intersect_Shape_Result2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Intersect_Shape_Result2d :: ^Physics_Intersect_Shape_Result2d_Class
Physics_Intersect_Shape_Result3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Intersect_Shape_Result3d :: ^Physics_Intersect_Shape_Result3d_Class
Physics_Material_Class :: struct { using _: Resource_Class }
Physics_Material :: ^Physics_Material_Class
Physics_Point_Query_Parameters2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Point_Query_Parameters2d :: ^Physics_Point_Query_Parameters2d_Class
Physics_Point_Query_Parameters3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Point_Query_Parameters3d :: ^Physics_Point_Query_Parameters3d_Class
Physics_Ray_Query_Parameters2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Ray_Query_Parameters2d :: ^Physics_Ray_Query_Parameters2d_Class
Physics_Ray_Query_Parameters3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Ray_Query_Parameters3d :: ^Physics_Ray_Query_Parameters3d_Class
Physics_Server2d_Class :: struct { using _: Object_Class }
Physics_Server2d :: ^Physics_Server2d_Class
Physics_Server2d_Extension_Class :: struct { using _: Physics_Server2d_Class }
Physics_Server2d_Extension :: ^Physics_Server2d_Extension_Class
Physics_Server2d_Manager_Class :: struct { using _: Object_Class }
Physics_Server2d_Manager :: ^Physics_Server2d_Manager_Class
Physics_Server3d_Class :: struct { using _: Object_Class }
Physics_Server3d :: ^Physics_Server3d_Class
Physics_Server3d_Extension_Class :: struct { using _: Physics_Server3d_Class }
Physics_Server3d_Extension :: ^Physics_Server3d_Extension_Class
Physics_Server3d_Manager_Class :: struct { using _: Object_Class }
Physics_Server3d_Manager :: ^Physics_Server3d_Manager_Class
Physics_Server3d_Rendering_Server_Handler_Class :: struct { using _: Object_Class }
Physics_Server3d_Rendering_Server_Handler :: ^Physics_Server3d_Rendering_Server_Handler_Class
Physics_Shape_Query_Parameters2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Shape_Query_Parameters2d :: ^Physics_Shape_Query_Parameters2d_Class
Physics_Shape_Query_Parameters3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Shape_Query_Parameters3d :: ^Physics_Shape_Query_Parameters3d_Class
Physics_Test_Motion_Parameters2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Test_Motion_Parameters2d :: ^Physics_Test_Motion_Parameters2d_Class
Physics_Test_Motion_Parameters3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Test_Motion_Parameters3d :: ^Physics_Test_Motion_Parameters3d_Class
Physics_Test_Motion_Result2d_Class :: struct { using _: Ref_Counted_Class }
Physics_Test_Motion_Result2d :: ^Physics_Test_Motion_Result2d_Class
Physics_Test_Motion_Result3d_Class :: struct { using _: Ref_Counted_Class }
Physics_Test_Motion_Result3d :: ^Physics_Test_Motion_Result3d_Class
Pin_Joint2d_Class :: struct { using _: Joint2d_Class }
Pin_Joint2d :: ^Pin_Joint2d_Class
Pin_Joint3d_Class :: struct { using _: Joint3d_Class }
Pin_Joint3d :: ^Pin_Joint3d_Class
Placeholder_Cubemap_Class :: struct { using _: Placeholder_Texture_Layered_Class }
Placeholder_Cubemap :: ^Placeholder_Cubemap_Class
Placeholder_Cubemap_Array_Class :: struct { using _: Placeholder_Texture_Layered_Class }
Placeholder_Cubemap_Array :: ^Placeholder_Cubemap_Array_Class
Placeholder_Material_Class :: struct { using _: Material_Class }
Placeholder_Material :: ^Placeholder_Material_Class
Placeholder_Mesh_Class :: struct { using _: Mesh_Class }
Placeholder_Mesh :: ^Placeholder_Mesh_Class
Placeholder_Texture2d_Class :: struct { using _: Texture2d_Class }
Placeholder_Texture2d :: ^Placeholder_Texture2d_Class
Placeholder_Texture2d_Array_Class :: struct { using _: Placeholder_Texture_Layered_Class }
Placeholder_Texture2d_Array :: ^Placeholder_Texture2d_Array_Class
Placeholder_Texture3d_Class :: struct { using _: Texture3d_Class }
Placeholder_Texture3d :: ^Placeholder_Texture3d_Class
Placeholder_Texture_Layered_Class :: struct { using _: Texture_Layered_Class }
Placeholder_Texture_Layered :: ^Placeholder_Texture_Layered_Class
Plane_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Plane_Mesh :: ^Plane_Mesh_Class
Point_Light2d_Class :: struct { using _: Light2d_Class }
Point_Light2d :: ^Point_Light2d_Class
Point_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Point_Mesh :: ^Point_Mesh_Class
Polygon2d_Class :: struct { using _: Node2d_Class }
Polygon2d :: ^Polygon2d_Class
Polygon_Occluder3d_Class :: struct { using _: Occluder3d_Class }
Polygon_Occluder3d :: ^Polygon_Occluder3d_Class
Polygon_Path_Finder_Class :: struct { using _: Resource_Class }
Polygon_Path_Finder :: ^Polygon_Path_Finder_Class
Popup_Class :: struct { using _: Window_Class }
Popup :: ^Popup_Class
Popup_Menu_Class :: struct { using _: Popup_Class }
Popup_Menu :: ^Popup_Menu_Class
Popup_Panel_Class :: struct { using _: Popup_Class }
Popup_Panel :: ^Popup_Panel_Class
Portable_Compressed_Texture2d_Class :: struct { using _: Texture2d_Class }
Portable_Compressed_Texture2d :: ^Portable_Compressed_Texture2d_Class
Primitive_Mesh_Class :: struct { using _: Mesh_Class }
Primitive_Mesh :: ^Primitive_Mesh_Class
Prism_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Prism_Mesh :: ^Prism_Mesh_Class
Procedural_Sky_Material_Class :: struct { using _: Material_Class }
Procedural_Sky_Material :: ^Procedural_Sky_Material_Class
Progress_Bar_Class :: struct { using _: Range_Class }
Progress_Bar :: ^Progress_Bar_Class
Project_Settings_Class :: struct { using _: Object_Class }
Project_Settings :: ^Project_Settings_Class
Property_Tweener_Class :: struct { using _: Tweener_Class }
Property_Tweener :: ^Property_Tweener_Class
Quad_Mesh_Class :: struct { using _: Plane_Mesh_Class }
Quad_Mesh :: ^Quad_Mesh_Class
Quad_Occluder3d_Class :: struct { using _: Occluder3d_Class }
Quad_Occluder3d :: ^Quad_Occluder3d_Class
Rd_Acceleration_Structure_Geometry_Class :: struct { using _: Ref_Counted_Class }
Rd_Acceleration_Structure_Geometry :: ^Rd_Acceleration_Structure_Geometry_Class
Rd_Acceleration_Structure_Instance_Class :: struct { using _: Ref_Counted_Class }
Rd_Acceleration_Structure_Instance :: ^Rd_Acceleration_Structure_Instance_Class
Rd_Attachment_Format_Class :: struct { using _: Ref_Counted_Class }
Rd_Attachment_Format :: ^Rd_Attachment_Format_Class
Rd_Framebuffer_Pass_Class :: struct { using _: Ref_Counted_Class }
Rd_Framebuffer_Pass :: ^Rd_Framebuffer_Pass_Class
Rd_Hit_Group_Class :: struct { using _: Ref_Counted_Class }
Rd_Hit_Group :: ^Rd_Hit_Group_Class
Rd_Pipeline_Color_Blend_State_Class :: struct { using _: Ref_Counted_Class }
Rd_Pipeline_Color_Blend_State :: ^Rd_Pipeline_Color_Blend_State_Class
Rd_Pipeline_Color_Blend_State_Attachment_Class :: struct { using _: Ref_Counted_Class }
Rd_Pipeline_Color_Blend_State_Attachment :: ^Rd_Pipeline_Color_Blend_State_Attachment_Class
Rd_Pipeline_Depth_Stencil_State_Class :: struct { using _: Ref_Counted_Class }
Rd_Pipeline_Depth_Stencil_State :: ^Rd_Pipeline_Depth_Stencil_State_Class
Rd_Pipeline_Multisample_State_Class :: struct { using _: Ref_Counted_Class }
Rd_Pipeline_Multisample_State :: ^Rd_Pipeline_Multisample_State_Class
Rd_Pipeline_Rasterization_State_Class :: struct { using _: Ref_Counted_Class }
Rd_Pipeline_Rasterization_State :: ^Rd_Pipeline_Rasterization_State_Class
Rd_Pipeline_Shader_Class :: struct { using _: Ref_Counted_Class }
Rd_Pipeline_Shader :: ^Rd_Pipeline_Shader_Class
Rd_Pipeline_Specialization_Constant_Class :: struct { using _: Ref_Counted_Class }
Rd_Pipeline_Specialization_Constant :: ^Rd_Pipeline_Specialization_Constant_Class
Rd_Sampler_State_Class :: struct { using _: Ref_Counted_Class }
Rd_Sampler_State :: ^Rd_Sampler_State_Class
Rd_Shader_File_Class :: struct { using _: Resource_Class }
Rd_Shader_File :: ^Rd_Shader_File_Class
Rd_Shader_Spirv_Class :: struct { using _: Resource_Class }
Rd_Shader_Spirv :: ^Rd_Shader_Spirv_Class
Rd_Shader_Source_Class :: struct { using _: Ref_Counted_Class }
Rd_Shader_Source :: ^Rd_Shader_Source_Class
Rd_Texture_Format_Class :: struct { using _: Ref_Counted_Class }
Rd_Texture_Format :: ^Rd_Texture_Format_Class
Rd_Texture_View_Class :: struct { using _: Ref_Counted_Class }
Rd_Texture_View :: ^Rd_Texture_View_Class
Rd_Uniform_Class :: struct { using _: Ref_Counted_Class }
Rd_Uniform :: ^Rd_Uniform_Class
Rd_Vertex_Attribute_Class :: struct { using _: Ref_Counted_Class }
Rd_Vertex_Attribute :: ^Rd_Vertex_Attribute_Class
Random_Number_Generator_Class :: struct { using _: Ref_Counted_Class }
Random_Number_Generator :: ^Random_Number_Generator_Class
Range_Class :: struct { using _: Control_Class }
Range :: ^Range_Class
Ray_Cast2d_Class :: struct { using _: Node2d_Class }
Ray_Cast2d :: ^Ray_Cast2d_Class
Ray_Cast3d_Class :: struct { using _: Node3d_Class }
Ray_Cast3d :: ^Ray_Cast3d_Class
Rectangle_Shape2d_Class :: struct { using _: Shape2d_Class }
Rectangle_Shape2d :: ^Rectangle_Shape2d_Class
Reference_Rect_Class :: struct { using _: Control_Class }
Reference_Rect :: ^Reference_Rect_Class
Reflection_Probe_Class :: struct { using _: Visual_Instance3d_Class }
Reflection_Probe :: ^Reflection_Probe_Class
Reg_Ex_Class :: struct { using _: Ref_Counted_Class }
Reg_Ex :: ^Reg_Ex_Class
Reg_Ex_Match_Class :: struct { using _: Ref_Counted_Class }
Reg_Ex_Match :: ^Reg_Ex_Match_Class
Remote_Transform2d_Class :: struct { using _: Node2d_Class }
Remote_Transform2d :: ^Remote_Transform2d_Class
Remote_Transform3d_Class :: struct { using _: Node3d_Class }
Remote_Transform3d :: ^Remote_Transform3d_Class
Render_Data_Class :: struct { using _: Object_Class }
Render_Data :: ^Render_Data_Class
Render_Data_Extension_Class :: struct { using _: Render_Data_Class }
Render_Data_Extension :: ^Render_Data_Extension_Class
Render_Data_Rd_Class :: struct { using _: Render_Data_Class }
Render_Data_Rd :: ^Render_Data_Rd_Class
Render_Scene_Buffers_Class :: struct { using _: Ref_Counted_Class }
Render_Scene_Buffers :: ^Render_Scene_Buffers_Class
Render_Scene_Buffers_Configuration_Class :: struct { using _: Ref_Counted_Class }
Render_Scene_Buffers_Configuration :: ^Render_Scene_Buffers_Configuration_Class
Render_Scene_Buffers_Extension_Class :: struct { using _: Render_Scene_Buffers_Class }
Render_Scene_Buffers_Extension :: ^Render_Scene_Buffers_Extension_Class
Render_Scene_Buffers_Rd_Class :: struct { using _: Render_Scene_Buffers_Class }
Render_Scene_Buffers_Rd :: ^Render_Scene_Buffers_Rd_Class
Render_Scene_Data_Class :: struct { using _: Object_Class }
Render_Scene_Data :: ^Render_Scene_Data_Class
Render_Scene_Data_Extension_Class :: struct { using _: Render_Scene_Data_Class }
Render_Scene_Data_Extension :: ^Render_Scene_Data_Extension_Class
Render_Scene_Data_Rd_Class :: struct { using _: Render_Scene_Data_Class }
Render_Scene_Data_Rd :: ^Render_Scene_Data_Rd_Class
Rendering_Device_Class :: struct { using _: Object_Class }
Rendering_Device :: ^Rendering_Device_Class
Rendering_Server_Class :: struct { using _: Object_Class }
Rendering_Server :: ^Rendering_Server_Class
Resource_Class :: struct { using _: Ref_Counted_Class }
Resource :: ^Resource_Class
Resource_Format_Loader_Class :: struct { using _: Ref_Counted_Class }
Resource_Format_Loader :: ^Resource_Format_Loader_Class
Resource_Format_Saver_Class :: struct { using _: Ref_Counted_Class }
Resource_Format_Saver :: ^Resource_Format_Saver_Class
Resource_Importer_Class :: struct { using _: Ref_Counted_Class }
Resource_Importer :: ^Resource_Importer_Class
Resource_Importer_Bm_Font_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Bm_Font :: ^Resource_Importer_Bm_Font_Class
Resource_Importer_Bit_Map_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Bit_Map :: ^Resource_Importer_Bit_Map_Class
Resource_Importer_Csv_Translation_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Csv_Translation :: ^Resource_Importer_Csv_Translation_Class
Resource_Importer_Dynamic_Font_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Dynamic_Font :: ^Resource_Importer_Dynamic_Font_Class
Resource_Importer_Image_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Image :: ^Resource_Importer_Image_Class
Resource_Importer_Image_Font_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Image_Font :: ^Resource_Importer_Image_Font_Class
Resource_Importer_Layered_Texture_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Layered_Texture :: ^Resource_Importer_Layered_Texture_Class
Resource_Importer_Mp3_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Mp3 :: ^Resource_Importer_Mp3_Class
Resource_Importer_Obj_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Obj :: ^Resource_Importer_Obj_Class
Resource_Importer_Ogg_Vorbis_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Ogg_Vorbis :: ^Resource_Importer_Ogg_Vorbis_Class
Resource_Importer_Svg_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Svg :: ^Resource_Importer_Svg_Class
Resource_Importer_Scene_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Scene :: ^Resource_Importer_Scene_Class
Resource_Importer_Shader_File_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Shader_File :: ^Resource_Importer_Shader_File_Class
Resource_Importer_Streamed_Texture_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Streamed_Texture :: ^Resource_Importer_Streamed_Texture_Class
Resource_Importer_Texture_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Texture :: ^Resource_Importer_Texture_Class
Resource_Importer_Texture_Atlas_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Texture_Atlas :: ^Resource_Importer_Texture_Atlas_Class
Resource_Importer_Wav_Class :: struct { using _: Resource_Importer_Class }
Resource_Importer_Wav :: ^Resource_Importer_Wav_Class
Resource_Loader_Class :: struct { using _: Object_Class }
Resource_Loader :: ^Resource_Loader_Class
Resource_Preloader_Class :: struct { using _: Node_Class }
Resource_Preloader :: ^Resource_Preloader_Class
Resource_Saver_Class :: struct { using _: Object_Class }
Resource_Saver :: ^Resource_Saver_Class
Resource_Uid_Class :: struct { using _: Object_Class }
Resource_Uid :: ^Resource_Uid_Class
Retarget_Modifier3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Retarget_Modifier3d :: ^Retarget_Modifier3d_Class
Ribbon_Trail_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Ribbon_Trail_Mesh :: ^Ribbon_Trail_Mesh_Class
Rich_Text_Effect_Class :: struct { using _: Resource_Class }
Rich_Text_Effect :: ^Rich_Text_Effect_Class
Rich_Text_Label_Class :: struct { using _: Control_Class }
Rich_Text_Label :: ^Rich_Text_Label_Class
Rigid_Body2d_Class :: struct { using _: Physics_Body2d_Class }
Rigid_Body2d :: ^Rigid_Body2d_Class
Rigid_Body3d_Class :: struct { using _: Physics_Body3d_Class }
Rigid_Body3d :: ^Rigid_Body3d_Class
Root_Motion_View_Class :: struct { using _: Visual_Instance3d_Class }
Root_Motion_View :: ^Root_Motion_View_Class
Scene_Multiplayer_Class :: struct { using _: Multiplayer_Api_Class }
Scene_Multiplayer :: ^Scene_Multiplayer_Class
Scene_Paint2d_Editor_Class :: struct { using _: Control_Class }
Scene_Paint2d_Editor :: ^Scene_Paint2d_Editor_Class
Scene_Replication_Config_Class :: struct { using _: Resource_Class }
Scene_Replication_Config :: ^Scene_Replication_Config_Class
Scene_State_Class :: struct { using _: Ref_Counted_Class }
Scene_State :: ^Scene_State_Class
Scene_Tree_Class :: struct { using _: Main_Loop_Class }
Scene_Tree :: ^Scene_Tree_Class
Scene_Tree_Timer_Class :: struct { using _: Ref_Counted_Class }
Scene_Tree_Timer :: ^Scene_Tree_Timer_Class
Script_Class :: struct { using _: Resource_Class }
Script :: ^Script_Class
Script_Backtrace_Class :: struct { using _: Ref_Counted_Class }
Script_Backtrace :: ^Script_Backtrace_Class
Script_Create_Dialog_Class :: struct { using _: Confirmation_Dialog_Class }
Script_Create_Dialog :: ^Script_Create_Dialog_Class
Script_Editor_Class :: struct { using _: Editor_Dock_Class }
Script_Editor :: ^Script_Editor_Class
Script_Editor_Base_Class :: struct { using _: V_Box_Container_Class }
Script_Editor_Base :: ^Script_Editor_Base_Class
Script_Extension_Class :: struct { using _: Script_Class }
Script_Extension :: ^Script_Extension_Class
Script_Language_Class :: struct { using _: Object_Class }
Script_Language :: ^Script_Language_Class
Script_Language_Extension_Class :: struct { using _: Script_Language_Class }
Script_Language_Extension :: ^Script_Language_Extension_Class
Scroll_Bar_Class :: struct { using _: Range_Class }
Scroll_Bar :: ^Scroll_Bar_Class
Scroll_Container_Class :: struct { using _: Container_Class }
Scroll_Container :: ^Scroll_Container_Class
Segment_Shape2d_Class :: struct { using _: Shape2d_Class }
Segment_Shape2d :: ^Segment_Shape2d_Class
Semaphore_Class :: struct { using _: Ref_Counted_Class }
Semaphore :: ^Semaphore_Class
Separation_Ray_Shape2d_Class :: struct { using _: Shape2d_Class }
Separation_Ray_Shape2d :: ^Separation_Ray_Shape2d_Class
Separation_Ray_Shape3d_Class :: struct { using _: Shape3d_Class }
Separation_Ray_Shape3d :: ^Separation_Ray_Shape3d_Class
Separator_Class :: struct { using _: Control_Class }
Separator :: ^Separator_Class
Shader_Class :: struct { using _: Resource_Class }
Shader :: ^Shader_Class
Shader_Globals_Override_Class :: struct { using _: Node_Class }
Shader_Globals_Override :: ^Shader_Globals_Override_Class
Shader_Include_Class :: struct { using _: Resource_Class }
Shader_Include :: ^Shader_Include_Class
Shader_Include_Db_Class :: struct { using _: Object_Class }
Shader_Include_Db :: ^Shader_Include_Db_Class
Shader_Material_Class :: struct { using _: Material_Class }
Shader_Material :: ^Shader_Material_Class
Shape2d_Class :: struct { using _: Resource_Class }
Shape2d :: ^Shape2d_Class
Shape3d_Class :: struct { using _: Resource_Class }
Shape3d :: ^Shape3d_Class
Shape_Cast2d_Class :: struct { using _: Node2d_Class }
Shape_Cast2d :: ^Shape_Cast2d_Class
Shape_Cast3d_Class :: struct { using _: Node3d_Class }
Shape_Cast3d :: ^Shape_Cast3d_Class
Shortcut_Class :: struct { using _: Resource_Class }
Shortcut :: ^Shortcut_Class
Skeleton2d_Class :: struct { using _: Node2d_Class }
Skeleton2d :: ^Skeleton2d_Class
Skeleton3d_Class :: struct { using _: Node3d_Class }
Skeleton3d :: ^Skeleton3d_Class
Skeleton_Ik3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Skeleton_Ik3d :: ^Skeleton_Ik3d_Class
Skeleton_Modification2d_Class :: struct { using _: Resource_Class }
Skeleton_Modification2d :: ^Skeleton_Modification2d_Class
Skeleton_Modification2dccdik_Class :: struct { using _: Skeleton_Modification2d_Class }
Skeleton_Modification2dccdik :: ^Skeleton_Modification2dccdik_Class
Skeleton_Modification2dfabrik_Class :: struct { using _: Skeleton_Modification2d_Class }
Skeleton_Modification2dfabrik :: ^Skeleton_Modification2dfabrik_Class
Skeleton_Modification2d_Jiggle_Class :: struct { using _: Skeleton_Modification2d_Class }
Skeleton_Modification2d_Jiggle :: ^Skeleton_Modification2d_Jiggle_Class
Skeleton_Modification2d_Look_At_Class :: struct { using _: Skeleton_Modification2d_Class }
Skeleton_Modification2d_Look_At :: ^Skeleton_Modification2d_Look_At_Class
Skeleton_Modification2d_Physical_Bones_Class :: struct { using _: Skeleton_Modification2d_Class }
Skeleton_Modification2d_Physical_Bones :: ^Skeleton_Modification2d_Physical_Bones_Class
Skeleton_Modification2d_Stack_Holder_Class :: struct { using _: Skeleton_Modification2d_Class }
Skeleton_Modification2d_Stack_Holder :: ^Skeleton_Modification2d_Stack_Holder_Class
Skeleton_Modification2d_Two_Bone_Ik_Class :: struct { using _: Skeleton_Modification2d_Class }
Skeleton_Modification2d_Two_Bone_Ik :: ^Skeleton_Modification2d_Two_Bone_Ik_Class
Skeleton_Modification_Stack2d_Class :: struct { using _: Resource_Class }
Skeleton_Modification_Stack2d :: ^Skeleton_Modification_Stack2d_Class
Skeleton_Modifier3d_Class :: struct { using _: Node3d_Class }
Skeleton_Modifier3d :: ^Skeleton_Modifier3d_Class
Skeleton_Profile_Class :: struct { using _: Resource_Class }
Skeleton_Profile :: ^Skeleton_Profile_Class
Skeleton_Profile_Humanoid_Class :: struct { using _: Skeleton_Profile_Class }
Skeleton_Profile_Humanoid :: ^Skeleton_Profile_Humanoid_Class
Skin_Class :: struct { using _: Resource_Class }
Skin :: ^Skin_Class
Skin_Reference_Class :: struct { using _: Ref_Counted_Class }
Skin_Reference :: ^Skin_Reference_Class
Sky_Class :: struct { using _: Resource_Class }
Sky :: ^Sky_Class
Slider_Class :: struct { using _: Range_Class }
Slider :: ^Slider_Class
Slider_Joint3d_Class :: struct { using _: Joint3d_Class }
Slider_Joint3d :: ^Slider_Joint3d_Class
Socket_Server_Class :: struct { using _: Ref_Counted_Class }
Socket_Server :: ^Socket_Server_Class
Soft_Body3d_Class :: struct { using _: Mesh_Instance3d_Class }
Soft_Body3d :: ^Soft_Body3d_Class
Sphere_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Sphere_Mesh :: ^Sphere_Mesh_Class
Sphere_Occluder3d_Class :: struct { using _: Occluder3d_Class }
Sphere_Occluder3d :: ^Sphere_Occluder3d_Class
Sphere_Shape3d_Class :: struct { using _: Shape3d_Class }
Sphere_Shape3d :: ^Sphere_Shape3d_Class
Spin_Box_Class :: struct { using _: Range_Class }
Spin_Box :: ^Spin_Box_Class
Spline_Ik3d_Class :: struct { using _: Chain_Ik3d_Class }
Spline_Ik3d :: ^Spline_Ik3d_Class
Split_Container_Class :: struct { using _: Container_Class }
Split_Container :: ^Split_Container_Class
Spot_Light3d_Class :: struct { using _: Light3d_Class }
Spot_Light3d :: ^Spot_Light3d_Class
Spring_Arm3d_Class :: struct { using _: Node3d_Class }
Spring_Arm3d :: ^Spring_Arm3d_Class
Spring_Bone_Collision3d_Class :: struct { using _: Node3d_Class }
Spring_Bone_Collision3d :: ^Spring_Bone_Collision3d_Class
Spring_Bone_Collision_Capsule3d_Class :: struct { using _: Spring_Bone_Collision3d_Class }
Spring_Bone_Collision_Capsule3d :: ^Spring_Bone_Collision_Capsule3d_Class
Spring_Bone_Collision_Plane3d_Class :: struct { using _: Spring_Bone_Collision3d_Class }
Spring_Bone_Collision_Plane3d :: ^Spring_Bone_Collision_Plane3d_Class
Spring_Bone_Collision_Sphere3d_Class :: struct { using _: Spring_Bone_Collision3d_Class }
Spring_Bone_Collision_Sphere3d :: ^Spring_Bone_Collision_Sphere3d_Class
Spring_Bone_Simulator3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Spring_Bone_Simulator3d :: ^Spring_Bone_Simulator3d_Class
Sprite2d_Class :: struct { using _: Node2d_Class }
Sprite2d :: ^Sprite2d_Class
Sprite3d_Class :: struct { using _: Sprite_Base3d_Class }
Sprite3d :: ^Sprite3d_Class
Sprite_Base3d_Class :: struct { using _: Geometry_Instance3d_Class }
Sprite_Base3d :: ^Sprite_Base3d_Class
Sprite_Frames_Class :: struct { using _: Resource_Class }
Sprite_Frames :: ^Sprite_Frames_Class
Standard_Material3d_Class :: struct { using _: Base_Material3d_Class }
Standard_Material3d :: ^Standard_Material3d_Class
Static_Body2d_Class :: struct { using _: Physics_Body2d_Class }
Static_Body2d :: ^Static_Body2d_Class
Static_Body3d_Class :: struct { using _: Physics_Body3d_Class }
Static_Body3d :: ^Static_Body3d_Class
Status_Indicator_Class :: struct { using _: Node_Class }
Status_Indicator :: ^Status_Indicator_Class
Stream_Peer_Class :: struct { using _: Ref_Counted_Class }
Stream_Peer :: ^Stream_Peer_Class
Stream_Peer_Buffer_Class :: struct { using _: Stream_Peer_Class }
Stream_Peer_Buffer :: ^Stream_Peer_Buffer_Class
Stream_Peer_Extension_Class :: struct { using _: Stream_Peer_Class }
Stream_Peer_Extension :: ^Stream_Peer_Extension_Class
Stream_Peer_Gzip_Class :: struct { using _: Stream_Peer_Class }
Stream_Peer_Gzip :: ^Stream_Peer_Gzip_Class
Stream_Peer_Socket_Class :: struct { using _: Stream_Peer_Class }
Stream_Peer_Socket :: ^Stream_Peer_Socket_Class
Stream_Peer_Tcp_Class :: struct { using _: Stream_Peer_Socket_Class }
Stream_Peer_Tcp :: ^Stream_Peer_Tcp_Class
Stream_Peer_Tls_Class :: struct { using _: Stream_Peer_Class }
Stream_Peer_Tls :: ^Stream_Peer_Tls_Class
Stream_Peer_Uds_Class :: struct { using _: Stream_Peer_Socket_Class }
Stream_Peer_Uds :: ^Stream_Peer_Uds_Class
Streamed_Texture2d_Class :: struct { using _: Texture2d_Class }
Streamed_Texture2d :: ^Streamed_Texture2d_Class
Style_Box_Class :: struct { using _: Resource_Class }
Style_Box :: ^Style_Box_Class
Style_Box_Empty_Class :: struct { using _: Style_Box_Class }
Style_Box_Empty :: ^Style_Box_Empty_Class
Style_Box_Flat_Class :: struct { using _: Style_Box_Class }
Style_Box_Flat :: ^Style_Box_Flat_Class
Style_Box_Line_Class :: struct { using _: Style_Box_Class }
Style_Box_Line :: ^Style_Box_Line_Class
Style_Box_Texture_Class :: struct { using _: Style_Box_Class }
Style_Box_Texture :: ^Style_Box_Texture_Class
Sub_Viewport_Class :: struct { using _: Viewport_Class }
Sub_Viewport :: ^Sub_Viewport_Class
Sub_Viewport_Container_Class :: struct { using _: Container_Class }
Sub_Viewport_Container :: ^Sub_Viewport_Container_Class
Subtween_Tweener_Class :: struct { using _: Tweener_Class }
Subtween_Tweener :: ^Subtween_Tweener_Class
Surface_Tool_Class :: struct { using _: Ref_Counted_Class }
Surface_Tool :: ^Surface_Tool_Class
Syntax_Highlighter_Class :: struct { using _: Resource_Class }
Syntax_Highlighter :: ^Syntax_Highlighter_Class
System_Font_Class :: struct { using _: Font_Class }
System_Font :: ^System_Font_Class
Tcp_Server_Class :: struct { using _: Socket_Server_Class }
Tcp_Server :: ^Tcp_Server_Class
Tls_Options_Class :: struct { using _: Ref_Counted_Class }
Tls_Options :: ^Tls_Options_Class
Tab_Bar_Class :: struct { using _: Control_Class }
Tab_Bar :: ^Tab_Bar_Class
Tab_Container_Class :: struct { using _: Container_Class }
Tab_Container :: ^Tab_Container_Class
Text_Edit_Class :: struct { using _: Control_Class }
Text_Edit :: ^Text_Edit_Class
Text_Line_Class :: struct { using _: Ref_Counted_Class }
Text_Line :: ^Text_Line_Class
Text_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Text_Mesh :: ^Text_Mesh_Class
Text_Paragraph_Class :: struct { using _: Ref_Counted_Class }
Text_Paragraph :: ^Text_Paragraph_Class
Text_Server_Class :: struct { using _: Ref_Counted_Class }
Text_Server :: ^Text_Server_Class
Text_Server_Advanced_Class :: struct { using _: Text_Server_Extension_Class }
Text_Server_Advanced :: ^Text_Server_Advanced_Class
Text_Server_Dummy_Class :: struct { using _: Text_Server_Extension_Class }
Text_Server_Dummy :: ^Text_Server_Dummy_Class
Text_Server_Extension_Class :: struct { using _: Text_Server_Class }
Text_Server_Extension :: ^Text_Server_Extension_Class
Text_Server_Manager_Class :: struct { using _: Object_Class }
Text_Server_Manager :: ^Text_Server_Manager_Class
Texture_Class :: struct { using _: Resource_Class }
Texture :: ^Texture_Class
Texture2d_Class :: struct { using _: Texture_Class }
Texture2d :: ^Texture2d_Class
Texture2d_Array_Class :: struct { using _: Image_Texture_Layered_Class }
Texture2d_Array :: ^Texture2d_Array_Class
Texture2d_Array_Rd_Class :: struct { using _: Texture_Layered_Rd_Class }
Texture2d_Array_Rd :: ^Texture2d_Array_Rd_Class
Texture2drd_Class :: struct { using _: Texture2d_Class }
Texture2drd :: ^Texture2drd_Class
Texture3d_Class :: struct { using _: Texture_Class }
Texture3d :: ^Texture3d_Class
Texture3drd_Class :: struct { using _: Texture3d_Class }
Texture3drd :: ^Texture3drd_Class
Texture_Button_Class :: struct { using _: Base_Button_Class }
Texture_Button :: ^Texture_Button_Class
Texture_Cubemap_Array_Rd_Class :: struct { using _: Texture_Layered_Rd_Class }
Texture_Cubemap_Array_Rd :: ^Texture_Cubemap_Array_Rd_Class
Texture_Cubemap_Rd_Class :: struct { using _: Texture_Layered_Rd_Class }
Texture_Cubemap_Rd :: ^Texture_Cubemap_Rd_Class
Texture_Layered_Class :: struct { using _: Texture_Class }
Texture_Layered :: ^Texture_Layered_Class
Texture_Layered_Rd_Class :: struct { using _: Texture_Layered_Class }
Texture_Layered_Rd :: ^Texture_Layered_Rd_Class
Texture_Progress_Bar_Class :: struct { using _: Range_Class }
Texture_Progress_Bar :: ^Texture_Progress_Bar_Class
Texture_Rect_Class :: struct { using _: Control_Class }
Texture_Rect :: ^Texture_Rect_Class
Texture_Streaming_Class :: struct { using _: Object_Class }
Texture_Streaming :: ^Texture_Streaming_Class
Theme_Class :: struct { using _: Resource_Class }
Theme :: ^Theme_Class
Theme_Db_Class :: struct { using _: Object_Class }
Theme_Db :: ^Theme_Db_Class
Thread_Class :: struct { using _: Ref_Counted_Class }
Thread :: ^Thread_Class
Tile_Data_Class :: struct { using _: Object_Class }
Tile_Data :: ^Tile_Data_Class
Tile_Map_Class :: struct { using _: Node2d_Class }
Tile_Map :: ^Tile_Map_Class
Tile_Map_Layer_Class :: struct { using _: Node2d_Class }
Tile_Map_Layer :: ^Tile_Map_Layer_Class
Tile_Map_Pattern_Class :: struct { using _: Resource_Class }
Tile_Map_Pattern :: ^Tile_Map_Pattern_Class
Tile_Set_Class :: struct { using _: Resource_Class }
Tile_Set :: ^Tile_Set_Class
Tile_Set_Atlas_Source_Class :: struct { using _: Tile_Set_Source_Class }
Tile_Set_Atlas_Source :: ^Tile_Set_Atlas_Source_Class
Tile_Set_Scenes_Collection_Source_Class :: struct { using _: Tile_Set_Source_Class }
Tile_Set_Scenes_Collection_Source :: ^Tile_Set_Scenes_Collection_Source_Class
Tile_Set_Source_Class :: struct { using _: Resource_Class }
Tile_Set_Source :: ^Tile_Set_Source_Class
Time_Class :: struct { using _: Object_Class }
Time :: ^Time_Class
Timer_Class :: struct { using _: Node_Class }
Timer :: ^Timer_Class
Torus_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Torus_Mesh :: ^Torus_Mesh_Class
Touch_Screen_Button_Class :: struct { using _: Node2d_Class }
Touch_Screen_Button :: ^Touch_Screen_Button_Class
Trail3d_Class :: struct { using _: Line_Base3d_Class }
Trail3d :: ^Trail3d_Class
Translation_Class :: struct { using _: Resource_Class }
Translation :: ^Translation_Class
Translation_Domain_Class :: struct { using _: Ref_Counted_Class }
Translation_Domain :: ^Translation_Domain_Class
Translation_Server_Class :: struct { using _: Object_Class }
Translation_Server :: ^Translation_Server_Class
Tree_Class :: struct { using _: Control_Class }
Tree :: ^Tree_Class
Tree_Item_Class :: struct { using _: Object_Class }
Tree_Item :: ^Tree_Item_Class
Triangle_Mesh_Class :: struct { using _: Ref_Counted_Class }
Triangle_Mesh :: ^Triangle_Mesh_Class
Tube_Trail_Mesh_Class :: struct { using _: Primitive_Mesh_Class }
Tube_Trail_Mesh :: ^Tube_Trail_Mesh_Class
Tween_Class :: struct { using _: Ref_Counted_Class }
Tween :: ^Tween_Class
Tweener_Class :: struct { using _: Ref_Counted_Class }
Tweener :: ^Tweener_Class
Two_Bone_Ik3d_Class :: struct { using _: Ik_Modifier3d_Class }
Two_Bone_Ik3d :: ^Two_Bone_Ik3d_Class
Udp_Server_Class :: struct { using _: Ref_Counted_Class }
Udp_Server :: ^Udp_Server_Class
Uds_Server_Class :: struct { using _: Socket_Server_Class }
Uds_Server :: ^Uds_Server_Class
Upnp_Class :: struct { using _: Ref_Counted_Class }
Upnp :: ^Upnp_Class
Upnp_Device_Class :: struct { using _: Ref_Counted_Class }
Upnp_Device :: ^Upnp_Device_Class
Undo_Redo_Class :: struct { using _: Object_Class }
Undo_Redo :: ^Undo_Redo_Class
Uniform_Set_Cache_Rd_Class :: struct { using _: Object_Class }
Uniform_Set_Cache_Rd :: ^Uniform_Set_Cache_Rd_Class
V_Box_Container_Class :: struct { using _: Box_Container_Class }
V_Box_Container :: ^V_Box_Container_Class
V_Flow_Container_Class :: struct { using _: Flow_Container_Class }
V_Flow_Container :: ^V_Flow_Container_Class
V_Scroll_Bar_Class :: struct { using _: Scroll_Bar_Class }
V_Scroll_Bar :: ^V_Scroll_Bar_Class
V_Separator_Class :: struct { using _: Separator_Class }
V_Separator :: ^V_Separator_Class
V_Slider_Class :: struct { using _: Slider_Class }
V_Slider :: ^V_Slider_Class
V_Split_Container_Class :: struct { using _: Split_Container_Class }
V_Split_Container :: ^V_Split_Container_Class
Vehicle_Body3d_Class :: struct { using _: Rigid_Body3d_Class }
Vehicle_Body3d :: ^Vehicle_Body3d_Class
Vehicle_Wheel3d_Class :: struct { using _: Node3d_Class }
Vehicle_Wheel3d :: ^Vehicle_Wheel3d_Class
Video_Stream_Class :: struct { using _: Resource_Class }
Video_Stream :: ^Video_Stream_Class
Video_Stream_Playback_Class :: struct { using _: Resource_Class }
Video_Stream_Playback :: ^Video_Stream_Playback_Class
Video_Stream_Player_Class :: struct { using _: Control_Class }
Video_Stream_Player :: ^Video_Stream_Player_Class
Video_Stream_Theora_Class :: struct { using _: Video_Stream_Class }
Video_Stream_Theora :: ^Video_Stream_Theora_Class
Viewport_Class :: struct { using _: Node_Class }
Viewport :: ^Viewport_Class
Viewport_Texture_Class :: struct { using _: Texture2d_Class }
Viewport_Texture :: ^Viewport_Texture_Class
Virtual_Joystick_Class :: struct { using _: Control_Class }
Virtual_Joystick :: ^Virtual_Joystick_Class
Visible_On_Screen_Enabler2d_Class :: struct { using _: Visible_On_Screen_Notifier2d_Class }
Visible_On_Screen_Enabler2d :: ^Visible_On_Screen_Enabler2d_Class
Visible_On_Screen_Enabler3d_Class :: struct { using _: Visible_On_Screen_Notifier3d_Class }
Visible_On_Screen_Enabler3d :: ^Visible_On_Screen_Enabler3d_Class
Visible_On_Screen_Notifier2d_Class :: struct { using _: Node2d_Class }
Visible_On_Screen_Notifier2d :: ^Visible_On_Screen_Notifier2d_Class
Visible_On_Screen_Notifier3d_Class :: struct { using _: Visual_Instance3d_Class }
Visible_On_Screen_Notifier3d :: ^Visible_On_Screen_Notifier3d_Class
Visual_Instance3d_Class :: struct { using _: Node3d_Class }
Visual_Instance3d :: ^Visual_Instance3d_Class
Visual_Shader_Class :: struct { using _: Shader_Class }
Visual_Shader :: ^Visual_Shader_Class
Visual_Shader_Group_Class :: struct { using _: Resource_Class }
Visual_Shader_Group :: ^Visual_Shader_Group_Class
Visual_Shader_Node_Class :: struct { using _: Resource_Class }
Visual_Shader_Node :: ^Visual_Shader_Node_Class
Visual_Shader_Node_Billboard_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Billboard :: ^Visual_Shader_Node_Billboard_Class
Visual_Shader_Node_Boolean_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_Boolean_Constant :: ^Visual_Shader_Node_Boolean_Constant_Class
Visual_Shader_Node_Boolean_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Boolean_Parameter :: ^Visual_Shader_Node_Boolean_Parameter_Class
Visual_Shader_Node_Clamp_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Clamp :: ^Visual_Shader_Node_Clamp_Class
Visual_Shader_Node_Color_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_Color_Constant :: ^Visual_Shader_Node_Color_Constant_Class
Visual_Shader_Node_Color_Func_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Color_Func :: ^Visual_Shader_Node_Color_Func_Class
Visual_Shader_Node_Color_Op_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Color_Op :: ^Visual_Shader_Node_Color_Op_Class
Visual_Shader_Node_Color_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Color_Parameter :: ^Visual_Shader_Node_Color_Parameter_Class
Visual_Shader_Node_Comment_Class :: struct { using _: Visual_Shader_Node_Frame_Class }
Visual_Shader_Node_Comment :: ^Visual_Shader_Node_Comment_Class
Visual_Shader_Node_Compare_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Compare :: ^Visual_Shader_Node_Compare_Class
Visual_Shader_Node_Constant_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Constant :: ^Visual_Shader_Node_Constant_Class
Visual_Shader_Node_Cubemap_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Cubemap :: ^Visual_Shader_Node_Cubemap_Class
Visual_Shader_Node_Cubemap_Parameter_Class :: struct { using _: Visual_Shader_Node_Texture_Parameter_Class }
Visual_Shader_Node_Cubemap_Parameter :: ^Visual_Shader_Node_Cubemap_Parameter_Class
Visual_Shader_Node_Curve_Texture_Class :: struct { using _: Visual_Shader_Node_Resizable_Base_Class }
Visual_Shader_Node_Curve_Texture :: ^Visual_Shader_Node_Curve_Texture_Class
Visual_Shader_Node_Curve_Xyz_Texture_Class :: struct { using _: Visual_Shader_Node_Resizable_Base_Class }
Visual_Shader_Node_Curve_Xyz_Texture :: ^Visual_Shader_Node_Curve_Xyz_Texture_Class
Visual_Shader_Node_Custom_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Custom :: ^Visual_Shader_Node_Custom_Class
Visual_Shader_Node_Derivative_Func_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Derivative_Func :: ^Visual_Shader_Node_Derivative_Func_Class
Visual_Shader_Node_Determinant_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Determinant :: ^Visual_Shader_Node_Determinant_Class
Visual_Shader_Node_Distance_Fade_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Distance_Fade :: ^Visual_Shader_Node_Distance_Fade_Class
Visual_Shader_Node_Dot_Product_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Dot_Product :: ^Visual_Shader_Node_Dot_Product_Class
Visual_Shader_Node_Expression_Class :: struct { using _: Visual_Shader_Node_Group_Base_Class }
Visual_Shader_Node_Expression :: ^Visual_Shader_Node_Expression_Class
Visual_Shader_Node_Face_Forward_Class :: struct { using _: Visual_Shader_Node_Vector_Base_Class }
Visual_Shader_Node_Face_Forward :: ^Visual_Shader_Node_Face_Forward_Class
Visual_Shader_Node_Float_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_Float_Constant :: ^Visual_Shader_Node_Float_Constant_Class
Visual_Shader_Node_Float_Func_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Float_Func :: ^Visual_Shader_Node_Float_Func_Class
Visual_Shader_Node_Float_Op_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Float_Op :: ^Visual_Shader_Node_Float_Op_Class
Visual_Shader_Node_Float_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Float_Parameter :: ^Visual_Shader_Node_Float_Parameter_Class
Visual_Shader_Node_Frame_Class :: struct { using _: Visual_Shader_Node_Resizable_Base_Class }
Visual_Shader_Node_Frame :: ^Visual_Shader_Node_Frame_Class
Visual_Shader_Node_Fresnel_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Fresnel :: ^Visual_Shader_Node_Fresnel_Class
Visual_Shader_Node_Global_Expression_Class :: struct { using _: Visual_Shader_Node_Expression_Class }
Visual_Shader_Node_Global_Expression :: ^Visual_Shader_Node_Global_Expression_Class
Visual_Shader_Node_Group_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Group :: ^Visual_Shader_Node_Group_Class
Visual_Shader_Node_Group_Base_Class :: struct { using _: Visual_Shader_Node_Resizable_Base_Class }
Visual_Shader_Node_Group_Base :: ^Visual_Shader_Node_Group_Base_Class
Visual_Shader_Node_Group_Input_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Group_Input :: ^Visual_Shader_Node_Group_Input_Class
Visual_Shader_Node_Group_Output_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Group_Output :: ^Visual_Shader_Node_Group_Output_Class
Visual_Shader_Node_If_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_If :: ^Visual_Shader_Node_If_Class
Visual_Shader_Node_Input_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Input :: ^Visual_Shader_Node_Input_Class
Visual_Shader_Node_Int_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_Int_Constant :: ^Visual_Shader_Node_Int_Constant_Class
Visual_Shader_Node_Int_Func_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Int_Func :: ^Visual_Shader_Node_Int_Func_Class
Visual_Shader_Node_Int_Op_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Int_Op :: ^Visual_Shader_Node_Int_Op_Class
Visual_Shader_Node_Int_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Int_Parameter :: ^Visual_Shader_Node_Int_Parameter_Class
Visual_Shader_Node_Is_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Is :: ^Visual_Shader_Node_Is_Class
Visual_Shader_Node_Linear_Scene_Depth_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Linear_Scene_Depth :: ^Visual_Shader_Node_Linear_Scene_Depth_Class
Visual_Shader_Node_Mix_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Mix :: ^Visual_Shader_Node_Mix_Class
Visual_Shader_Node_Multiply_Add_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Multiply_Add :: ^Visual_Shader_Node_Multiply_Add_Class
Visual_Shader_Node_Outer_Product_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Outer_Product :: ^Visual_Shader_Node_Outer_Product_Class
Visual_Shader_Node_Output_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Output :: ^Visual_Shader_Node_Output_Class
Visual_Shader_Node_Parameter_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Parameter :: ^Visual_Shader_Node_Parameter_Class
Visual_Shader_Node_Parameter_Ref_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Parameter_Ref :: ^Visual_Shader_Node_Parameter_Ref_Class
Visual_Shader_Node_Particle_Accelerator_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Particle_Accelerator :: ^Visual_Shader_Node_Particle_Accelerator_Class
Visual_Shader_Node_Particle_Box_Emitter_Class :: struct { using _: Visual_Shader_Node_Particle_Emitter_Class }
Visual_Shader_Node_Particle_Box_Emitter :: ^Visual_Shader_Node_Particle_Box_Emitter_Class
Visual_Shader_Node_Particle_Cone_Velocity_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Particle_Cone_Velocity :: ^Visual_Shader_Node_Particle_Cone_Velocity_Class
Visual_Shader_Node_Particle_Emit_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Particle_Emit :: ^Visual_Shader_Node_Particle_Emit_Class
Visual_Shader_Node_Particle_Emitter_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Particle_Emitter :: ^Visual_Shader_Node_Particle_Emitter_Class
Visual_Shader_Node_Particle_Mesh_Emitter_Class :: struct { using _: Visual_Shader_Node_Particle_Emitter_Class }
Visual_Shader_Node_Particle_Mesh_Emitter :: ^Visual_Shader_Node_Particle_Mesh_Emitter_Class
Visual_Shader_Node_Particle_Multiply_By_Axis_Angle_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Particle_Multiply_By_Axis_Angle :: ^Visual_Shader_Node_Particle_Multiply_By_Axis_Angle_Class
Visual_Shader_Node_Particle_Output_Class :: struct { using _: Visual_Shader_Node_Output_Class }
Visual_Shader_Node_Particle_Output :: ^Visual_Shader_Node_Particle_Output_Class
Visual_Shader_Node_Particle_Randomness_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Particle_Randomness :: ^Visual_Shader_Node_Particle_Randomness_Class
Visual_Shader_Node_Particle_Ring_Emitter_Class :: struct { using _: Visual_Shader_Node_Particle_Emitter_Class }
Visual_Shader_Node_Particle_Ring_Emitter :: ^Visual_Shader_Node_Particle_Ring_Emitter_Class
Visual_Shader_Node_Particle_Sphere_Emitter_Class :: struct { using _: Visual_Shader_Node_Particle_Emitter_Class }
Visual_Shader_Node_Particle_Sphere_Emitter :: ^Visual_Shader_Node_Particle_Sphere_Emitter_Class
Visual_Shader_Node_Proximity_Fade_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Proximity_Fade :: ^Visual_Shader_Node_Proximity_Fade_Class
Visual_Shader_Node_Random_Range_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Random_Range :: ^Visual_Shader_Node_Random_Range_Class
Visual_Shader_Node_Remap_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Remap :: ^Visual_Shader_Node_Remap_Class
Visual_Shader_Node_Reroute_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Reroute :: ^Visual_Shader_Node_Reroute_Class
Visual_Shader_Node_Resizable_Base_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Resizable_Base :: ^Visual_Shader_Node_Resizable_Base_Class
Visual_Shader_Node_Rotation_By_Axis_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Rotation_By_Axis :: ^Visual_Shader_Node_Rotation_By_Axis_Class
Visual_Shader_Node_Sdf_Raymarch_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Sdf_Raymarch :: ^Visual_Shader_Node_Sdf_Raymarch_Class
Visual_Shader_Node_Sdf_To_Screen_Uv_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Sdf_To_Screen_Uv :: ^Visual_Shader_Node_Sdf_To_Screen_Uv_Class
Visual_Shader_Node_Sample3d_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Sample3d :: ^Visual_Shader_Node_Sample3d_Class
Visual_Shader_Node_Screen_Normal_World_Space_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Screen_Normal_World_Space :: ^Visual_Shader_Node_Screen_Normal_World_Space_Class
Visual_Shader_Node_Screen_Uv_To_Sdf_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Screen_Uv_To_Sdf :: ^Visual_Shader_Node_Screen_Uv_To_Sdf_Class
Visual_Shader_Node_Smooth_Step_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Smooth_Step :: ^Visual_Shader_Node_Smooth_Step_Class
Visual_Shader_Node_Step_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Step :: ^Visual_Shader_Node_Step_Class
Visual_Shader_Node_Switch_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Switch :: ^Visual_Shader_Node_Switch_Class
Visual_Shader_Node_Texture_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Texture :: ^Visual_Shader_Node_Texture_Class
Visual_Shader_Node_Texture2d_Array_Class :: struct { using _: Visual_Shader_Node_Sample3d_Class }
Visual_Shader_Node_Texture2d_Array :: ^Visual_Shader_Node_Texture2d_Array_Class
Visual_Shader_Node_Texture2d_Array_Parameter_Class :: struct { using _: Visual_Shader_Node_Texture_Parameter_Class }
Visual_Shader_Node_Texture2d_Array_Parameter :: ^Visual_Shader_Node_Texture2d_Array_Parameter_Class
Visual_Shader_Node_Texture2d_Parameter_Class :: struct { using _: Visual_Shader_Node_Texture_Parameter_Class }
Visual_Shader_Node_Texture2d_Parameter :: ^Visual_Shader_Node_Texture2d_Parameter_Class
Visual_Shader_Node_Texture3d_Class :: struct { using _: Visual_Shader_Node_Sample3d_Class }
Visual_Shader_Node_Texture3d :: ^Visual_Shader_Node_Texture3d_Class
Visual_Shader_Node_Texture3d_Parameter_Class :: struct { using _: Visual_Shader_Node_Texture_Parameter_Class }
Visual_Shader_Node_Texture3d_Parameter :: ^Visual_Shader_Node_Texture3d_Parameter_Class
Visual_Shader_Node_Texture_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Texture_Parameter :: ^Visual_Shader_Node_Texture_Parameter_Class
Visual_Shader_Node_Texture_Parameter_Triplanar_Class :: struct { using _: Visual_Shader_Node_Texture_Parameter_Class }
Visual_Shader_Node_Texture_Parameter_Triplanar :: ^Visual_Shader_Node_Texture_Parameter_Triplanar_Class
Visual_Shader_Node_Texture_Sdf_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Texture_Sdf :: ^Visual_Shader_Node_Texture_Sdf_Class
Visual_Shader_Node_Texture_Sdf_Normal_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Texture_Sdf_Normal :: ^Visual_Shader_Node_Texture_Sdf_Normal_Class
Visual_Shader_Node_Transform_Compose_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Transform_Compose :: ^Visual_Shader_Node_Transform_Compose_Class
Visual_Shader_Node_Transform_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_Transform_Constant :: ^Visual_Shader_Node_Transform_Constant_Class
Visual_Shader_Node_Transform_Decompose_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Transform_Decompose :: ^Visual_Shader_Node_Transform_Decompose_Class
Visual_Shader_Node_Transform_Func_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Transform_Func :: ^Visual_Shader_Node_Transform_Func_Class
Visual_Shader_Node_Transform_Op_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Transform_Op :: ^Visual_Shader_Node_Transform_Op_Class
Visual_Shader_Node_Transform_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Transform_Parameter :: ^Visual_Shader_Node_Transform_Parameter_Class
Visual_Shader_Node_Transform_Vec_Mult_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Transform_Vec_Mult :: ^Visual_Shader_Node_Transform_Vec_Mult_Class
Visual_Shader_Node_U_Int_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_U_Int_Constant :: ^Visual_Shader_Node_U_Int_Constant_Class
Visual_Shader_Node_U_Int_Func_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_U_Int_Func :: ^Visual_Shader_Node_U_Int_Func_Class
Visual_Shader_Node_U_Int_Op_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_U_Int_Op :: ^Visual_Shader_Node_U_Int_Op_Class
Visual_Shader_Node_U_Int_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_U_Int_Parameter :: ^Visual_Shader_Node_U_Int_Parameter_Class
Visual_Shader_Node_Uv_Func_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Uv_Func :: ^Visual_Shader_Node_Uv_Func_Class
Visual_Shader_Node_Uv_Polar_Coord_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Uv_Polar_Coord :: ^Visual_Shader_Node_Uv_Polar_Coord_Class
Visual_Shader_Node_Varying_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Varying :: ^Visual_Shader_Node_Varying_Class
Visual_Shader_Node_Varying_Getter_Class :: struct { using _: Visual_Shader_Node_Varying_Class }
Visual_Shader_Node_Varying_Getter :: ^Visual_Shader_Node_Varying_Getter_Class
Visual_Shader_Node_Varying_Setter_Class :: struct { using _: Visual_Shader_Node_Varying_Class }
Visual_Shader_Node_Varying_Setter :: ^Visual_Shader_Node_Varying_Setter_Class
Visual_Shader_Node_Vec2_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_Vec2_Constant :: ^Visual_Shader_Node_Vec2_Constant_Class
Visual_Shader_Node_Vec2_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Vec2_Parameter :: ^Visual_Shader_Node_Vec2_Parameter_Class
Visual_Shader_Node_Vec3_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_Vec3_Constant :: ^Visual_Shader_Node_Vec3_Constant_Class
Visual_Shader_Node_Vec3_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Vec3_Parameter :: ^Visual_Shader_Node_Vec3_Parameter_Class
Visual_Shader_Node_Vec4_Constant_Class :: struct { using _: Visual_Shader_Node_Constant_Class }
Visual_Shader_Node_Vec4_Constant :: ^Visual_Shader_Node_Vec4_Constant_Class
Visual_Shader_Node_Vec4_Parameter_Class :: struct { using _: Visual_Shader_Node_Parameter_Class }
Visual_Shader_Node_Vec4_Parameter :: ^Visual_Shader_Node_Vec4_Parameter_Class
Visual_Shader_Node_Vector_Base_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_Vector_Base :: ^Visual_Shader_Node_Vector_Base_Class
Visual_Shader_Node_Vector_Compose_Class :: struct { using _: Visual_Shader_Node_Vector_Base_Class }
Visual_Shader_Node_Vector_Compose :: ^Visual_Shader_Node_Vector_Compose_Class
Visual_Shader_Node_Vector_Decompose_Class :: struct { using _: Visual_Shader_Node_Vector_Base_Class }
Visual_Shader_Node_Vector_Decompose :: ^Visual_Shader_Node_Vector_Decompose_Class
Visual_Shader_Node_Vector_Distance_Class :: struct { using _: Visual_Shader_Node_Vector_Base_Class }
Visual_Shader_Node_Vector_Distance :: ^Visual_Shader_Node_Vector_Distance_Class
Visual_Shader_Node_Vector_Func_Class :: struct { using _: Visual_Shader_Node_Vector_Base_Class }
Visual_Shader_Node_Vector_Func :: ^Visual_Shader_Node_Vector_Func_Class
Visual_Shader_Node_Vector_Len_Class :: struct { using _: Visual_Shader_Node_Vector_Base_Class }
Visual_Shader_Node_Vector_Len :: ^Visual_Shader_Node_Vector_Len_Class
Visual_Shader_Node_Vector_Op_Class :: struct { using _: Visual_Shader_Node_Vector_Base_Class }
Visual_Shader_Node_Vector_Op :: ^Visual_Shader_Node_Vector_Op_Class
Visual_Shader_Node_Vector_Refract_Class :: struct { using _: Visual_Shader_Node_Vector_Base_Class }
Visual_Shader_Node_Vector_Refract :: ^Visual_Shader_Node_Vector_Refract_Class
Visual_Shader_Node_World_Position_From_Depth_Class :: struct { using _: Visual_Shader_Node_Class }
Visual_Shader_Node_World_Position_From_Depth :: ^Visual_Shader_Node_World_Position_From_Depth_Class
Voxel_Gi_Class :: struct { using _: Visual_Instance3d_Class }
Voxel_Gi :: ^Voxel_Gi_Class
Voxel_Gi_Data_Class :: struct { using _: Resource_Class }
Voxel_Gi_Data :: ^Voxel_Gi_Data_Class
Weak_Ref_Class :: struct { using _: Ref_Counted_Class }
Weak_Ref :: ^Weak_Ref_Class
Web_Rtc_Data_Channel_Class :: struct { using _: Packet_Peer_Class }
Web_Rtc_Data_Channel :: ^Web_Rtc_Data_Channel_Class
Web_Rtc_Data_Channel_Extension_Class :: struct { using _: Web_Rtc_Data_Channel_Class }
Web_Rtc_Data_Channel_Extension :: ^Web_Rtc_Data_Channel_Extension_Class
Web_Rtc_Multiplayer_Peer_Class :: struct { using _: Multiplayer_Peer_Class }
Web_Rtc_Multiplayer_Peer :: ^Web_Rtc_Multiplayer_Peer_Class
Web_Rtc_Peer_Connection_Class :: struct { using _: Ref_Counted_Class }
Web_Rtc_Peer_Connection :: ^Web_Rtc_Peer_Connection_Class
Web_Rtc_Peer_Connection_Extension_Class :: struct { using _: Web_Rtc_Peer_Connection_Class }
Web_Rtc_Peer_Connection_Extension :: ^Web_Rtc_Peer_Connection_Extension_Class
Web_Socket_Multiplayer_Peer_Class :: struct { using _: Multiplayer_Peer_Class }
Web_Socket_Multiplayer_Peer :: ^Web_Socket_Multiplayer_Peer_Class
Web_Socket_Peer_Class :: struct { using _: Packet_Peer_Class }
Web_Socket_Peer :: ^Web_Socket_Peer_Class
Web_Xr_Interface_Class :: struct { using _: Xr_Interface_Class }
Web_Xr_Interface :: ^Web_Xr_Interface_Class
Window_Class :: struct { using _: Viewport_Class }
Window :: ^Window_Class
Worker_Thread_Pool_Class :: struct { using _: Object_Class }
Worker_Thread_Pool :: ^Worker_Thread_Pool_Class
World2d_Class :: struct { using _: Resource_Class }
World2d :: ^World2d_Class
World3d_Class :: struct { using _: Resource_Class }
World3d :: ^World3d_Class
World_Boundary_Shape2d_Class :: struct { using _: Shape2d_Class }
World_Boundary_Shape2d :: ^World_Boundary_Shape2d_Class
World_Boundary_Shape3d_Class :: struct { using _: Shape3d_Class }
World_Boundary_Shape3d :: ^World_Boundary_Shape3d_Class
World_Environment_Class :: struct { using _: Node_Class }
World_Environment :: ^World_Environment_Class
X509_Certificate_Class :: struct { using _: Resource_Class }
X509_Certificate :: ^X509_Certificate_Class
Xml_Parser_Class :: struct { using _: Ref_Counted_Class }
Xml_Parser :: ^Xml_Parser_Class
Xr_Anchor3d_Class :: struct { using _: Xr_Node3d_Class }
Xr_Anchor3d :: ^Xr_Anchor3d_Class
Xr_Body_Modifier3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Xr_Body_Modifier3d :: ^Xr_Body_Modifier3d_Class
Xr_Body_Tracker_Class :: struct { using _: Xr_Positional_Tracker_Class }
Xr_Body_Tracker :: ^Xr_Body_Tracker_Class
Xr_Camera3d_Class :: struct { using _: Camera3d_Class }
Xr_Camera3d :: ^Xr_Camera3d_Class
Xr_Controller3d_Class :: struct { using _: Xr_Node3d_Class }
Xr_Controller3d :: ^Xr_Controller3d_Class
Xr_Controller_Tracker_Class :: struct { using _: Xr_Positional_Tracker_Class }
Xr_Controller_Tracker :: ^Xr_Controller_Tracker_Class
Xr_Face_Modifier3d_Class :: struct { using _: Node3d_Class }
Xr_Face_Modifier3d :: ^Xr_Face_Modifier3d_Class
Xr_Face_Tracker_Class :: struct { using _: Xr_Tracker_Class }
Xr_Face_Tracker :: ^Xr_Face_Tracker_Class
Xr_Hand_Modifier3d_Class :: struct { using _: Skeleton_Modifier3d_Class }
Xr_Hand_Modifier3d :: ^Xr_Hand_Modifier3d_Class
Xr_Hand_Tracker_Class :: struct { using _: Xr_Positional_Tracker_Class }
Xr_Hand_Tracker :: ^Xr_Hand_Tracker_Class
Xr_Interface_Class :: struct { using _: Ref_Counted_Class }
Xr_Interface :: ^Xr_Interface_Class
Xr_Interface_Extension_Class :: struct { using _: Xr_Interface_Class }
Xr_Interface_Extension :: ^Xr_Interface_Extension_Class
Xr_Node3d_Class :: struct { using _: Node3d_Class }
Xr_Node3d :: ^Xr_Node3d_Class
Xr_Origin3d_Class :: struct { using _: Node3d_Class }
Xr_Origin3d :: ^Xr_Origin3d_Class
Xr_Pose_Class :: struct { using _: Ref_Counted_Class }
Xr_Pose :: ^Xr_Pose_Class
Xr_Positional_Tracker_Class :: struct { using _: Xr_Tracker_Class }
Xr_Positional_Tracker :: ^Xr_Positional_Tracker_Class
Xr_Server_Class :: struct { using _: Object_Class }
Xr_Server :: ^Xr_Server_Class
Xr_Tracker_Class :: struct { using _: Ref_Counted_Class }
Xr_Tracker :: ^Xr_Tracker_Class
Xrvrs_Class :: struct { using _: Object_Class }
Xrvrs :: ^Xrvrs_Class
Zip_Packer_Class :: struct { using _: Ref_Counted_Class }
Zip_Packer :: ^Zip_Packer_Class
Zip_Reader_Class :: struct { using _: Ref_Counted_Class }
Zip_Reader :: ^Zip_Reader_Class
Side :: enum int {
    Left = 0,
    Top = 1,
    Right = 2,
    Bottom = 3,
}
Corner :: enum int {
    Top_Left = 0,
    Top_Right = 1,
    Bottom_Right = 2,
    Bottom_Left = 3,
}
Orientation :: enum int {
    Vertical = 1,
    Horizontal = 0,
}
Clock_Direction :: enum int {
    Clockwise = 0,
    Counterclockwise = 1,
}
Horizontal_Alignment :: enum int {
    Left = 0,
    Center = 1,
    Right = 2,
    Fill = 3,
}
Vertical_Alignment :: enum int {
    Top = 0,
    Center = 1,
    Bottom = 2,
    Fill = 3,
}
Inline_Alignment :: enum int {
    Top_To = 0,
    Center_To = 1,
    Baseline_To = 3,
    Bottom_To = 2,
    To_Top = 0,
    To_Center = 4,
    To_Baseline = 8,
    To_Bottom = 12,
    Top = 0,
    Center = 5,
    Bottom = 14,
    Image_Mask = 3,
    Text_Mask = 12,
}
Euler_Order :: enum int {
    Xyz = 0,
    Xzy = 1,
    Yxz = 2,
    Yzx = 3,
    Zxy = 4,
    Zyx = 5,
}
Key :: enum int {
    None = 0,
    Special = 4194304,
    Escape = 4194305,
    Tab = 4194306,
    Backtab = 4194307,
    Backspace = 4194308,
    Enter = 4194309,
    Kp_Enter = 4194310,
    Insert = 4194311,
    Delete = 4194312,
    Pause = 4194313,
    Print = 4194314,
    Sysreq = 4194315,
    Clear = 4194316,
    Home = 4194317,
    End = 4194318,
    Left = 4194319,
    Up = 4194320,
    Right = 4194321,
    Down = 4194322,
    Pageup = 4194323,
    Pagedown = 4194324,
    Shift = 4194325,
    Ctrl = 4194326,
    Meta = 4194327,
    Alt = 4194328,
    Capslock = 4194329,
    Numlock = 4194330,
    Scrolllock = 4194331,
    F1 = 4194332,
    F2 = 4194333,
    F3 = 4194334,
    F4 = 4194335,
    F5 = 4194336,
    F6 = 4194337,
    F7 = 4194338,
    F8 = 4194339,
    F9 = 4194340,
    F10 = 4194341,
    F11 = 4194342,
    F12 = 4194343,
    F13 = 4194344,
    F14 = 4194345,
    F15 = 4194346,
    F16 = 4194347,
    F17 = 4194348,
    F18 = 4194349,
    F19 = 4194350,
    F20 = 4194351,
    F21 = 4194352,
    F22 = 4194353,
    F23 = 4194354,
    F24 = 4194355,
    F25 = 4194356,
    F26 = 4194357,
    F27 = 4194358,
    F28 = 4194359,
    F29 = 4194360,
    F30 = 4194361,
    F31 = 4194362,
    F32 = 4194363,
    F33 = 4194364,
    F34 = 4194365,
    F35 = 4194366,
    Kp_Multiply = 4194433,
    Kp_Divide = 4194434,
    Kp_Subtract = 4194435,
    Kp_Period = 4194436,
    Kp_Add = 4194437,
    Kp_0 = 4194438,
    Kp_1 = 4194439,
    Kp_2 = 4194440,
    Kp_3 = 4194441,
    Kp_4 = 4194442,
    Kp_5 = 4194443,
    Kp_6 = 4194444,
    Kp_7 = 4194445,
    Kp_8 = 4194446,
    Kp_9 = 4194447,
    Menu = 4194370,
    Hyper = 4194371,
    Help = 4194373,
    Back = 4194376,
    Forward = 4194377,
    Stop = 4194378,
    Refresh = 4194379,
    Volumedown = 4194380,
    Volumemute = 4194381,
    Volumeup = 4194382,
    Mediaplay = 4194388,
    Mediastop = 4194389,
    Mediaprevious = 4194390,
    Medianext = 4194391,
    Mediarecord = 4194392,
    Homepage = 4194393,
    Favorites = 4194394,
    Search = 4194395,
    Standby = 4194396,
    Openurl = 4194397,
    Launchmail = 4194398,
    Launchmedia = 4194399,
    Launch0 = 4194400,
    Launch1 = 4194401,
    Launch2 = 4194402,
    Launch3 = 4194403,
    Launch4 = 4194404,
    Launch5 = 4194405,
    Launch6 = 4194406,
    Launch7 = 4194407,
    Launch8 = 4194408,
    Launch9 = 4194409,
    Launcha = 4194410,
    Launchb = 4194411,
    Launchc = 4194412,
    Launchd = 4194413,
    Launche = 4194414,
    Launchf = 4194415,
    Globe = 4194416,
    Keyboard = 4194417,
    Jis_Eisu = 4194418,
    Jis_Kana = 4194419,
    Unknown = 8388607,
    Space = 32,
    Exclam = 33,
    Quotedbl = 34,
    Numbersign = 35,
    Dollar = 36,
    Percent = 37,
    Ampersand = 38,
    Apostrophe = 39,
    Parenleft = 40,
    Parenright = 41,
    Asterisk = 42,
    Plus = 43,
    Comma = 44,
    Minus = 45,
    Period = 46,
    Slash = 47,
    _0 = 48,
    _1 = 49,
    _2 = 50,
    _3 = 51,
    _4 = 52,
    _5 = 53,
    _6 = 54,
    _7 = 55,
    _8 = 56,
    _9 = 57,
    Colon = 58,
    Semicolon = 59,
    Less = 60,
    Equal = 61,
    Greater = 62,
    Question = 63,
    At = 64,
    A = 65,
    B = 66,
    C = 67,
    D = 68,
    E = 69,
    F = 70,
    G = 71,
    H = 72,
    I = 73,
    J = 74,
    K = 75,
    L = 76,
    M = 77,
    N = 78,
    O = 79,
    P = 80,
    Q = 81,
    R = 82,
    S = 83,
    T = 84,
    U = 85,
    V = 86,
    W = 87,
    X = 88,
    Y = 89,
    Z = 90,
    Bracketleft = 91,
    Backslash = 92,
    Bracketright = 93,
    Asciicircum = 94,
    Underscore = 95,
    Quoteleft = 96,
    Braceleft = 123,
    Bar = 124,
    Braceright = 125,
    Asciitilde = 126,
    Yen = 165,
    Section = 167,
}
Key_Location :: enum int {
    Unspecified = 0,
    Left = 1,
    Right = 2,
}
Mouse_Button :: enum int {
    None = 0,
    Left = 1,
    Right = 2,
    Middle = 3,
    Wheel_Up = 4,
    Wheel_Down = 5,
    Wheel_Left = 6,
    Wheel_Right = 7,
    Xbutton1 = 8,
    Xbutton2 = 9,
}
Joy_Button :: enum int {
    Invalid = -1,
    A = 0,
    B = 1,
    X = 2,
    Y = 3,
    Back = 4,
    Guide = 5,
    Start = 6,
    Left_Stick = 7,
    Right_Stick = 8,
    Left_Shoulder = 9,
    Right_Shoulder = 10,
    Dpad_Up = 11,
    Dpad_Down = 12,
    Dpad_Left = 13,
    Dpad_Right = 14,
    Misc1 = 15,
    Paddle1 = 16,
    Paddle2 = 17,
    Paddle3 = 18,
    Paddle4 = 19,
    Touchpad = 20,
    Misc2 = 21,
    Misc3 = 22,
    Misc4 = 23,
    Misc5 = 24,
    Misc6 = 25,
    Sdl_Max = 26,
    Max = 128,
}
Joy_Axis :: enum int {
    Invalid = -1,
    Left_X = 0,
    Left_Y = 1,
    Right_X = 2,
    Right_Y = 3,
    Trigger_Left = 4,
    Trigger_Right = 5,
    Sdl_Max = 6,
    Max = 10,
}
Midi_Message :: enum int {
    Midi_Message_None = 0,
    Midi_Message_Note_Off = 8,
    Midi_Message_Note_On = 9,
    Midi_Message_Aftertouch = 10,
    Midi_Message_Control_Change = 11,
    Midi_Message_Program_Change = 12,
    Midi_Message_Channel_Pressure = 13,
    Midi_Message_Pitch_Bend = 14,
    Midi_Message_System_Exclusive = 240,
    Midi_Message_Quarter_Frame = 241,
    Midi_Message_Song_Position_Pointer = 242,
    Midi_Message_Song_Select = 243,
    Midi_Message_Tune_Request = 246,
    Midi_Message_Timing_Clock = 248,
    Midi_Message_Start = 250,
    Midi_Message_Continue = 251,
    Midi_Message_Stop = 252,
    Midi_Message_Active_Sensing = 254,
    Midi_Message_System_Reset = 255,
}
Error :: enum int {
    Ok = 0,
    Failed = 1,
    Err_Unavailable = 2,
    Err_Unconfigured = 3,
    Err_Unauthorized = 4,
    Err_Parameter_Range_Error = 5,
    Err_Out_Of_Memory = 6,
    Err_File_Not_Found = 7,
    Err_File_Bad_Drive = 8,
    Err_File_Bad_Path = 9,
    Err_File_No_Permission = 10,
    Err_File_Already_In_Use = 11,
    Err_File_Cant_Open = 12,
    Err_File_Cant_Write = 13,
    Err_File_Cant_Read = 14,
    Err_File_Unrecognized = 15,
    Err_File_Corrupt = 16,
    Err_File_Missing_Dependencies = 17,
    Err_File_Eof = 18,
    Err_Cant_Open = 19,
    Err_Cant_Create = 20,
    Err_Query_Failed = 21,
    Err_Already_In_Use = 22,
    Err_Locked = 23,
    Err_Timeout = 24,
    Err_Cant_Connect = 25,
    Err_Cant_Resolve = 26,
    Err_Connection_Error = 27,
    Err_Cant_Acquire_Resource = 28,
    Err_Cant_Fork = 29,
    Err_Invalid_Data = 30,
    Err_Invalid_Parameter = 31,
    Err_Already_Exists = 32,
    Err_Does_Not_Exist = 33,
    Err_Database_Cant_Read = 34,
    Err_Database_Cant_Write = 35,
    Err_Compilation_Failed = 36,
    Err_Method_Not_Found = 37,
    Err_Link_Failed = 38,
    Err_Script_Failed = 39,
    Err_Cyclic_Link = 40,
    Err_Invalid_Declaration = 41,
    Err_Duplicate_Symbol = 42,
    Err_Parse_Error = 43,
    Err_Busy = 44,
    Err_Skip = 45,
    Err_Help = 46,
    Err_Bug = 47,
    Err_Printer_On_Fire = 48,
}
Property_Hint :: enum int {
    None = 0,
    Range = 1,
    Enum = 2,
    Enum_Suggestion = 3,
    Exp_Easing = 4,
    Link = 5,
    Flags = 6,
    Layers_2d_Render = 7,
    Layers_2d_Physics = 8,
    Layers_2d_Navigation = 9,
    Layers_3d_Render = 10,
    Layers_3d_Physics = 11,
    Layers_3d_Navigation = 12,
    Layers_Avoidance = 37,
    File = 13,
    Dir = 14,
    Global_File = 15,
    Global_Dir = 16,
    Resource_Type = 17,
    Multiline_Text = 18,
    Expression = 19,
    Placeholder_Text = 20,
    Color_No_Alpha = 21,
    Object_Id = 22,
    Type_String = 23,
    Node_Path_To_Edited_Node = 24,
    Object_Too_Big = 25,
    Node_Path_Valid_Types = 26,
    Save_File = 27,
    Global_Save_File = 28,
    Int_Is_Objectid = 29,
    Int_Is_Pointer = 30,
    Array_Type = 31,
    Dictionary_Type = 38,
    Locale_Id = 32,
    Localizable_String = 33,
    Node_Type = 34,
    Hide_Quaternion_Edit = 35,
    Password = 36,
    Tool_Button = 39,
    Oneshot = 40,
    Group_Enable = 42,
    Input_Name = 43,
    File_Path = 44,
    Audio_Bus = 45,
    Max = 46,
}

Key_Modifier_Mask :: enum i64 {
    Key_Code_Mask = 8388607,
    Key_Modifier_Mask = 2130706432,
    Key_Mask_Cmd_Or_Ctrl = 16777216,
    Key_Mask_Shift = 33554432,
    Key_Mask_Alt = 67108864,
    Key_Mask_Meta = 134217728,
    Key_Mask_Ctrl = 268435456,
    Key_Mask_Kpad = 536870912,
    Key_Mask_Group_Switch = 1073741824,
}
Mouse_Button_Mask :: enum i64 {
    Left = 1,
    Right = 2,
    Middle = 4,
    Mb_Xbutton1 = 128,
    Mb_Xbutton2 = 256,
}
Property_Usage_Flags :: enum i64 {
    Property_Usage_None = 0,
    Property_Usage_Storage = 2,
    Property_Usage_Editor = 4,
    Property_Usage_Internal = 8,
    Property_Usage_Checkable = 16,
    Property_Usage_Checked = 32,
    Property_Usage_Group = 64,
    Property_Usage_Category = 128,
    Property_Usage_Subgroup = 256,
    Property_Usage_Class_Is_Bitfield = 512,
    Property_Usage_No_Instance_State = 1024,
    Property_Usage_Restart_If_Changed = 2048,
    Property_Usage_Script_Variable = 4096,
    Property_Usage_Store_If_Null = 8192,
    Property_Usage_Update_All_If_Modified = 16384,
    Property_Usage_Script_Default_Value = 32768,
    Property_Usage_Class_Is_Enum = 65536,
    Property_Usage_Nil_Is_Variant = 131072,
    Property_Usage_Array = 262144,
    Property_Usage_Always_Duplicate = 524288,
    Property_Usage_Never_Duplicate = 1048576,
    Property_Usage_High_End_Gfx = 2097152,
    Property_Usage_Node_Path_From_Scene_Root = 4194304,
    Property_Usage_Resource_Not_Persistent = 8388608,
    Property_Usage_Keying_Increments = 16777216,
    Property_Usage_Deferred_Set_Resource = 33554432,
    Property_Usage_Editor_Instantiate_Object = 67108864,
    Property_Usage_Editor_Basic_Setting = 134217728,
    Property_Usage_Read_Only = 268435456,
    Property_Usage_Secret = 536870912,
    Property_Usage_Default = 6,
    Property_Usage_No_Editor = 2,
}
Method_Flags :: enum i64 {
    Method_Flag_Normal = 1,
    Method_Flag_Editor = 2,
    Method_Flag_Const = 4,
    Method_Flag_Virtual = 8,
    Method_Flag_Vararg = 16,
    Method_Flag_Static = 32,
    Method_Flag_Object_Core = 64,
    Method_Flag_Virtual_Required = 128,
    Default = 1,
}


init :: proc "contextless" () {
    __name: String_Name
    __name = new_string_name_cstring("sin", true)
    __sin_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("cos", true)
    __cos_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("tan", true)
    __tan_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("sinh", true)
    __sinh_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("cosh", true)
    __cosh_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("tanh", true)
    __tanh_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("asin", true)
    __asin_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("acos", true)
    __acos_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("atan", true)
    __atan_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("atan2", true)
    __atan2_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("asinh", true)
    __asinh_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("acosh", true)
    __acosh_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("atanh", true)
    __atanh_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("sqrt", true)
    __sqrt_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("fmod", true)
    __fmod_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("fposmod", true)
    __fposmod_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("posmod", true)
    __posmod_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3133453818)
    __name = new_string_name_cstring("floor", true)
    __floor_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 4776452)
    __name = new_string_name_cstring("floorf", true)
    __floorf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("floori", true)
    __floori_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2780425386)
    __name = new_string_name_cstring("ceil", true)
    __ceil_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 4776452)
    __name = new_string_name_cstring("ceilf", true)
    __ceilf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("ceili", true)
    __ceili_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2780425386)
    __name = new_string_name_cstring("round", true)
    __round_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 4776452)
    __name = new_string_name_cstring("roundf", true)
    __roundf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("roundi", true)
    __roundi_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2780425386)
    __name = new_string_name_cstring("abs", true)
    __abs_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 4776452)
    __name = new_string_name_cstring("absf", true)
    __absf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("absi", true)
    __absi_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2157319888)
    __name = new_string_name_cstring("sign", true)
    __sign_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 4776452)
    __name = new_string_name_cstring("signf", true)
    __signf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("signi", true)
    __signi_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2157319888)
    __name = new_string_name_cstring("snapped", true)
    __snapped_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 459914704)
    __name = new_string_name_cstring("snappedf", true)
    __snappedf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("snappedi", true)
    __snappedi_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3570758393)
    __name = new_string_name_cstring("pow", true)
    __pow_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("log", true)
    __log_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("exp", true)
    __exp_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("is_nan", true)
    __is_nan_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3569215213)
    __name = new_string_name_cstring("is_inf", true)
    __is_inf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3569215213)
    __name = new_string_name_cstring("is_equal_approx", true)
    __is_equal_approx_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1400789633)
    __name = new_string_name_cstring("is_zero_approx", true)
    __is_zero_approx_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3569215213)
    __name = new_string_name_cstring("is_finite", true)
    __is_finite_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3569215213)
    __name = new_string_name_cstring("ease", true)
    __ease_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("step_decimals", true)
    __step_decimals_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2780425386)
    __name = new_string_name_cstring("lerp", true)
    __lerp_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3389874542)
    __name = new_string_name_cstring("lerpf", true)
    __lerpf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 998901048)
    __name = new_string_name_cstring("cubic_interpolate", true)
    __cubic_interpolate_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1090965791)
    __name = new_string_name_cstring("cubic_interpolate_angle", true)
    __cubic_interpolate_angle_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1090965791)
    __name = new_string_name_cstring("cubic_interpolate_in_time", true)
    __cubic_interpolate_in_time_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 388121036)
    __name = new_string_name_cstring("cubic_interpolate_angle_in_time", true)
    __cubic_interpolate_angle_in_time_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 388121036)
    __name = new_string_name_cstring("bezier_interpolate", true)
    __bezier_interpolate_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1090965791)
    __name = new_string_name_cstring("bezier_derivative", true)
    __bezier_derivative_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1090965791)
    __name = new_string_name_cstring("angle_difference", true)
    __angle_difference_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("lerp_angle", true)
    __lerp_angle_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 998901048)
    __name = new_string_name_cstring("inverse_lerp", true)
    __inverse_lerp_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 998901048)
    __name = new_string_name_cstring("remap", true)
    __remap_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1090965791)
    __name = new_string_name_cstring("smoothstep", true)
    __smoothstep_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 998901048)
    __name = new_string_name_cstring("move_toward", true)
    __move_toward_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 998901048)
    __name = new_string_name_cstring("rotate_toward", true)
    __rotate_toward_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 998901048)
    __name = new_string_name_cstring("deg_to_rad", true)
    __deg_to_rad_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("rad_to_deg", true)
    __rad_to_deg_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("linear_to_db", true)
    __linear_to_db_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("db_to_linear", true)
    __db_to_linear_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2140049587)
    __name = new_string_name_cstring("wrap", true)
    __wrap_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3389874542)
    __name = new_string_name_cstring("wrapi", true)
    __wrapi_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 650295447)
    __name = new_string_name_cstring("wrapf", true)
    __wrapf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 998901048)
    __name = new_string_name_cstring("max", true)
    __max_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3896050336)
    __name = new_string_name_cstring("maxi", true)
    __maxi_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3133453818)
    __name = new_string_name_cstring("maxf", true)
    __maxf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("min", true)
    __min_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3896050336)
    __name = new_string_name_cstring("mini", true)
    __mini_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3133453818)
    __name = new_string_name_cstring("minf", true)
    __minf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("clamp", true)
    __clamp_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3389874542)
    __name = new_string_name_cstring("clampi", true)
    __clampi_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 650295447)
    __name = new_string_name_cstring("clampf", true)
    __clampf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 998901048)
    __name = new_string_name_cstring("nearest_po2", true)
    __nearest_po2_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2157319888)
    __name = new_string_name_cstring("pingpong", true)
    __pingpong_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("randomize", true)
    __randomize_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1691721052)
    __name = new_string_name_cstring("randi", true)
    __randi_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 701202648)
    __name = new_string_name_cstring("randf", true)
    __randf_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2086227845)
    __name = new_string_name_cstring("randi_range", true)
    __randi_range_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3133453818)
    __name = new_string_name_cstring("randf_range", true)
    __randf_range_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("randfn", true)
    __randfn_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 92296394)
    __name = new_string_name_cstring("seed", true)
    __seed_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 382931173)
    __name = new_string_name_cstring("rand_from_seed", true)
    __rand_from_seed_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1391063685)
    __name = new_string_name_cstring("weakref", true)
    __weakref_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 4776452)
    __name = new_string_name_cstring("typeof", true)
    __typeof_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 326422594)
    __name = new_string_name_cstring("type_convert", true)
    __type_convert_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2453062746)
    __name = new_string_name_cstring("str", true)
    __str_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 32569176)
    __name = new_string_name_cstring("error_string", true)
    __error_string_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 942708242)
    __name = new_string_name_cstring("type_string", true)
    __type_string_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 942708242)
    __name = new_string_name_cstring("print", true)
    __print_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("print_rich", true)
    __print_rich_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("printerr", true)
    __printerr_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("printt", true)
    __printt_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("prints", true)
    __prints_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("printraw", true)
    __printraw_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("print_verbose", true)
    __print_verbose_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("push_error", true)
    __push_error_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("push_warning", true)
    __push_warning_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2648703342)
    __name = new_string_name_cstring("var_to_str", true)
    __var_to_str_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 866625479)
    __name = new_string_name_cstring("str_to_var", true)
    __str_to_var_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1891498491)
    __name = new_string_name_cstring("var_to_bytes", true)
    __var_to_bytes_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2947269930)
    __name = new_string_name_cstring("bytes_to_var", true)
    __bytes_to_var_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 4249819452)
    __name = new_string_name_cstring("var_to_bytes_with_objects", true)
    __var_to_bytes_with_objects_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2947269930)
    __name = new_string_name_cstring("bytes_to_var_with_objects", true)
    __bytes_to_var_with_objects_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 4249819452)
    __name = new_string_name_cstring("hash", true)
    __hash_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 326422594)
    __name = new_string_name_cstring("instance_from_id", true)
    __instance_from_id_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1156694636)
    __name = new_string_name_cstring("is_instance_id_valid", true)
    __is_instance_id_valid_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 2232439758)
    __name = new_string_name_cstring("is_instance_valid", true)
    __is_instance_valid_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 996128841)
    __name = new_string_name_cstring("rid_allocate_id", true)
    __rid_allocate_id_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 701202648)
    __name = new_string_name_cstring("rid_from_int64", true)
    __rid_from_int64_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 3426892196)
    __name = new_string_name_cstring("is_same", true)
    __is_same_ptr = __bindgen_gde.variant_get_ptr_utility_function(&__name, 1409423524)
    __Performance_name = new_string_name_cstring("Performance", true)
    __Engine_name = new_string_name_cstring("Engine", true)
    __Project_Settings_name = new_string_name_cstring("ProjectSettings", true)
    __Os_name = new_string_name_cstring("OS", true)
    __Time_name = new_string_name_cstring("Time", true)
    __Class_Db_name = new_string_name_cstring("ClassDB", true)
    __Text_Server_Manager_name = new_string_name_cstring("TextServerManager", true)
    __Navigation_Server2d_Manager_name = new_string_name_cstring("NavigationServer2DManager", true)
    __Physics_Server2d_Manager_name = new_string_name_cstring("PhysicsServer2DManager", true)
    __Navigation_Server3d_Manager_name = new_string_name_cstring("NavigationServer3DManager", true)
    __Physics_Server3d_Manager_name = new_string_name_cstring("PhysicsServer3DManager", true)
    __Navigation_Mesh_Generator_name = new_string_name_cstring("NavigationMeshGenerator", true)
    __Ip_name = new_string_name_cstring("IP", true)
    __Geometry2d_name = new_string_name_cstring("Geometry2D", true)
    __Geometry3d_name = new_string_name_cstring("Geometry3D", true)
    __Resource_Loader_name = new_string_name_cstring("ResourceLoader", true)
    __Resource_Saver_name = new_string_name_cstring("ResourceSaver", true)
    __Marshalls_name = new_string_name_cstring("Marshalls", true)
    __Translation_Server_name = new_string_name_cstring("TranslationServer", true)
    __Input_name = new_string_name_cstring("Input", true)
    __Input_Map_name = new_string_name_cstring("InputMap", true)
    __Engine_Debugger_name = new_string_name_cstring("EngineDebugger", true)
    __Gd_Extension_Manager_name = new_string_name_cstring("GDExtensionManager", true)
    __Resource_Uid_name = new_string_name_cstring("ResourceUID", true)
    __Worker_Thread_Pool_name = new_string_name_cstring("WorkerThreadPool", true)
    __Theme_Db_name = new_string_name_cstring("ThemeDB", true)
    __Texture_Streaming_name = new_string_name_cstring("TextureStreaming", true)
    __Editor_Interface_name = new_string_name_cstring("EditorInterface", true)
    __Gd_Script_Language_Protocol_name = new_string_name_cstring("GDScriptLanguageProtocol", true)
    __Java_Class_Wrapper_name = new_string_name_cstring("JavaClassWrapper", true)
    __Java_Script_Bridge_name = new_string_name_cstring("JavaScriptBridge", true)
    __Accessibility_Server_name = new_string_name_cstring("AccessibilityServer", true)
    __Audio_Server_name = new_string_name_cstring("AudioServer", true)
    __Camera_Server_name = new_string_name_cstring("CameraServer", true)
    __Display_Server_name = new_string_name_cstring("DisplayServer", true)
    __Native_Menu_name = new_string_name_cstring("NativeMenu", true)
    __Rendering_Server_name = new_string_name_cstring("RenderingServer", true)
    __Navigation_Server2d_name = new_string_name_cstring("NavigationServer2D", true)
    __Navigation_Server3d_name = new_string_name_cstring("NavigationServer3D", true)
    __Physics_Server2d_name = new_string_name_cstring("PhysicsServer2D", true)
    __Physics_Server3d_name = new_string_name_cstring("PhysicsServer3D", true)
    __Xr_Server_name = new_string_name_cstring("XRServer", true)
    aes_context_init()
    a_star2d_init()
    a_star3d_init()
    a_star_grid2d_init()
    accept_dialog_init()
    accessibility_server_init()
    aim_modifier3d_init()
    animatable_body2d_init()
    animatable_body3d_init()
    animated_sprite2d_init()
    animated_sprite3d_init()
    animated_texture_init()
    animation_init()
    animation_library_init()
    animation_mixer_init()
    animation_node_init()
    animation_node_add2_init()
    animation_node_add3_init()
    animation_node_animation_init()
    animation_node_blend2_init()
    animation_node_blend3_init()
    animation_node_blend_space1d_init()
    animation_node_blend_space2d_init()
    animation_node_blend_tree_init()
    animation_node_extension_init()
    animation_node_observer_init()
    animation_node_observer_blend_space_init()
    animation_node_observer_one_shot_init()
    animation_node_observer_transition_init()
    animation_node_one_shot_init()
    animation_node_output_init()
    animation_node_state_machine_init()
    animation_node_state_machine_playback_init()
    animation_node_state_machine_transition_init()
    animation_node_sub2_init()
    animation_node_sync_init()
    animation_node_time_scale_init()
    animation_node_time_seek_init()
    animation_node_transition_init()
    animation_player_init()
    animation_root_node_init()
    animation_tree_init()
    area2d_init()
    area3d_init()
    area_light3d_init()
    array_mesh_init()
    array_occluder3d_init()
    aspect_ratio_container_init()
    atlas_texture_init()
    audio_bus_layout_init()
    audio_effect_init()
    audio_effect_amplify_init()
    audio_effect_band_limit_filter_init()
    audio_effect_band_pass_filter_init()
    audio_effect_capture_init()
    audio_effect_chorus_init()
    audio_effect_compressor_init()
    audio_effect_delay_init()
    audio_effect_distortion_init()
    audio_effect_eq_init()
    audio_effect_eq10_init()
    audio_effect_eq21_init()
    audio_effect_eq6_init()
    audio_effect_filter_init()
    audio_effect_hard_limiter_init()
    audio_effect_high_pass_filter_init()
    audio_effect_high_shelf_filter_init()
    audio_effect_instance_init()
    audio_effect_limiter_init()
    audio_effect_low_pass_filter_init()
    audio_effect_low_shelf_filter_init()
    audio_effect_notch_filter_init()
    audio_effect_panner_init()
    audio_effect_phaser_init()
    audio_effect_pitch_shift_init()
    audio_effect_record_init()
    audio_effect_reverb_init()
    audio_effect_spectrum_analyzer_init()
    audio_effect_spectrum_analyzer_instance_init()
    audio_effect_stereo_enhance_init()
    audio_listener2d_init()
    audio_listener3d_init()
    audio_sample_init()
    audio_sample_playback_init()
    audio_server_init()
    audio_stream_init()
    audio_stream_generator_init()
    audio_stream_generator_playback_init()
    audio_stream_interactive_init()
    audio_stream_mp3_init()
    audio_stream_microphone_init()
    audio_stream_ogg_vorbis_init()
    audio_stream_playback_init()
    audio_stream_playback_interactive_init()
    audio_stream_playback_ogg_vorbis_init()
    audio_stream_playback_playlist_init()
    audio_stream_playback_polyphonic_init()
    audio_stream_playback_resampled_init()
    audio_stream_playback_synchronized_init()
    audio_stream_player_init()
    audio_stream_player2d_init()
    audio_stream_player3d_init()
    audio_stream_playlist_init()
    audio_stream_polyphonic_init()
    audio_stream_randomizer_init()
    audio_stream_synchronized_init()
    audio_stream_wav_init()
    await_tweener_init()
    back_buffer_copy_init()
    base_button_init()
    base_material3d_init()
    bit_map_init()
    blit_material_init()
    bone2d_init()
    bone_attachment3d_init()
    bone_constraint3d_init()
    bone_map_init()
    bone_space_adjuster3d_init()
    bone_twist_disperser3d_init()
    box_container_init()
    box_mesh_init()
    box_occluder3d_init()
    box_shape3d_init()
    button_init()
    button_group_init()
    ccdik3d_init()
    cpu_particles2d_init()
    cpu_particles3d_init()
    csg_box3d_init()
    csg_combiner3d_init()
    csg_cylinder3d_init()
    csg_mesh3d_init()
    csg_polygon3d_init()
    csg_primitive3d_init()
    csg_shape3d_init()
    csg_sphere3d_init()
    csg_torus3d_init()
    callback_tweener_init()
    camera2d_init()
    camera3d_init()
    camera_attributes_init()
    camera_attributes_physical_init()
    camera_attributes_practical_init()
    camera_feed_init()
    camera_server_init()
    camera_texture_init()
    canvas_group_init()
    canvas_item_init()
    canvas_item_material_init()
    canvas_layer_init()
    canvas_modulate_init()
    canvas_texture_init()
    capsule_mesh_init()
    capsule_shape2d_init()
    capsule_shape3d_init()
    center_container_init()
    chain_ik3d_init()
    char_fx_transform_init()
    character_body2d_init()
    character_body3d_init()
    check_box_init()
    check_button_init()
    circle_shape2d_init()
    class_db_init()
    code_edit_init()
    code_highlighter_init()
    collision_object2d_init()
    collision_object3d_init()
    collision_polygon2d_init()
    collision_polygon3d_init()
    collision_shape2d_init()
    collision_shape3d_init()
    color_palette_init()
    color_picker_init()
    color_picker_button_init()
    color_rect_init()
    compositor_init()
    compositor_effect_init()
    compressed_cubemap_init()
    compressed_cubemap_array_init()
    compressed_texture2d_init()
    compressed_texture2d_array_init()
    compressed_texture3d_init()
    compressed_texture_layered_init()
    concave_polygon_shape2d_init()
    concave_polygon_shape3d_init()
    cone_twist_joint3d_init()
    config_file_init()
    confirmation_dialog_init()
    container_init()
    control_init()
    convert_transform_modifier3d_init()
    convex_polygon_shape2d_init()
    convex_polygon_shape3d_init()
    copy_transform_modifier3d_init()
    crypto_init()
    crypto_key_init()
    cubemap_init()
    cubemap_array_init()
    curve_init()
    curve2d_init()
    curve3d_init()
    curve_texture_init()
    curve_xyz_texture_init()
    cylinder_mesh_init()
    cylinder_shape3d_init()
    dpi_texture_init()
    dtls_server_init()
    damped_spring_joint2d_init()
    decal_init()
    dir_access_init()
    directional_light2d_init()
    directional_light3d_init()
    display_server_init()
    drawable_texture2d_init()
    e_net_connection_init()
    e_net_multiplayer_peer_init()
    e_net_packet_peer_init()
    editor_command_palette_init()
    editor_context_menu_plugin_init()
    editor_debugger_plugin_init()
    editor_debugger_session_init()
    editor_dock_init()
    editor_export_platform_init()
    editor_export_platform_android_init()
    editor_export_platform_apple_embedded_init()
    editor_export_platform_extension_init()
    editor_export_platform_ios_init()
    editor_export_platform_linux_bsd_init()
    editor_export_platform_mac_os_init()
    editor_export_platform_pc_init()
    editor_export_platform_vision_os_init()
    editor_export_platform_web_init()
    editor_export_platform_windows_init()
    editor_export_plugin_init()
    editor_export_preset_init()
    editor_feature_profile_init()
    editor_file_dialog_init()
    editor_file_system_init()
    editor_file_system_directory_init()
    editor_file_system_import_format_support_query_init()
    editor_import_plugin_init()
    editor_inspector_init()
    editor_inspector_plugin_init()
    editor_interface_init()
    editor_node3d_gizmo_init()
    editor_node3d_gizmo_plugin_init()
    editor_paths_init()
    editor_plugin_init()
    editor_property_init()
    editor_resource_conversion_plugin_init()
    editor_resource_picker_init()
    editor_resource_preview_init()
    editor_resource_preview_generator_init()
    editor_resource_tooltip_plugin_init()
    editor_scene_format_importer_init()
    editor_scene_format_importer_blend_init()
    editor_scene_format_importer_fbx2gltf_init()
    editor_scene_format_importer_gltf_init()
    editor_scene_format_importer_ufbx_init()
    editor_scene_post_import_init()
    editor_scene_post_import_plugin_init()
    editor_script_init()
    editor_script_picker_init()
    editor_selection_init()
    editor_settings_init()
    editor_spin_slider_init()
    editor_syntax_highlighter_init()
    editor_toaster_init()
    editor_translation_parser_plugin_init()
    editor_undo_redo_manager_init()
    editor_vcs_interface_init()
    encoded_object_as_id_init()
    engine_init()
    engine_debugger_init()
    engine_profiler_init()
    environment_init()
    expression_init()
    external_texture_init()
    fabrik3d_init()
    fbx_document_init()
    fbx_state_init()
    fast_noise_lite_init()
    file_access_init()
    file_dialog_init()
    file_system_dock_init()
    flow_container_init()
    fog_material_init()
    fog_volume_init()
    foldable_container_init()
    foldable_group_init()
    font_init()
    font_file_init()
    font_variation_init()
    framebuffer_cache_rd_init()
    fuzzy_search_init()
    fuzzy_search_match_init()
    gd_extension_init()
    gd_extension_manager_init()
    gd_script_init()
    gd_script_language_protocol_init()
    gd_script_syntax_highlighter_init()
    gd_script_text_document_init()
    gd_script_workspace_init()
    gltf_accessor_init()
    gltf_animation_init()
    gltf_buffer_view_init()
    gltf_camera_init()
    gltf_document_init()
    gltf_document_extension_init()
    gltf_document_extension_convert_importer_mesh_init()
    gltf_light_init()
    gltf_mesh_init()
    gltf_node_init()
    gltf_object_model_property_init()
    gltf_physics_body_init()
    gltf_physics_shape_init()
    gltf_skeleton_init()
    gltf_skin_init()
    gltf_spec_gloss_init()
    gltf_state_init()
    gltf_texture_init()
    gltf_texture_sampler_init()
    gpu_particles2d_init()
    gpu_particles3d_init()
    gpu_particles_attractor3d_init()
    gpu_particles_attractor_box3d_init()
    gpu_particles_attractor_sphere3d_init()
    gpu_particles_attractor_vector_field3d_init()
    gpu_particles_collision3d_init()
    gpu_particles_collision_box3d_init()
    gpu_particles_collision_height_field3d_init()
    gpu_particles_collision_sdf3d_init()
    gpu_particles_collision_sphere3d_init()
    generic6dof_joint3d_init()
    geometry2d_init()
    geometry3d_init()
    geometry_instance3d_init()
    godot_instance_init()
    gradient_init()
    gradient_texture1d_init()
    gradient_texture2d_init()
    graph_edit_init()
    graph_element_init()
    graph_frame_init()
    graph_node_init()
    grid_container_init()
    grid_map_init()
    grid_map_editor_plugin_init()
    groove_joint2d_init()
    h_box_container_init()
    h_flow_container_init()
    hmac_context_init()
    h_scroll_bar_init()
    h_separator_init()
    h_slider_init()
    h_split_container_init()
    http_client_init()
    http_request_init()
    hashing_context_init()
    height_map_shape3d_init()
    hinge_joint3d_init()
    ik_modifier3d_init()
    ip_init()
    image_init()
    image_format_loader_init()
    image_format_loader_extension_init()
    image_texture_init()
    image_texture3d_init()
    image_texture_layered_init()
    immediate_mesh_init()
    importer_mesh_init()
    importer_mesh_instance3d_init()
    input_init()
    input_event_init()
    input_event_action_init()
    input_event_from_window_init()
    input_event_gesture_init()
    input_event_joypad_button_init()
    input_event_joypad_motion_init()
    input_event_key_init()
    input_event_midi_init()
    input_event_magnify_gesture_init()
    input_event_mouse_init()
    input_event_mouse_button_init()
    input_event_mouse_motion_init()
    input_event_pan_gesture_init()
    input_event_screen_drag_init()
    input_event_screen_touch_init()
    input_event_shortcut_init()
    input_event_with_modifiers_init()
    input_map_init()
    instance_placeholder_init()
    interval_tweener_init()
    item_list_init()
    iterate_ik3d_init()
    jni_singleton_init()
    json_init()
    jsonrpc_init()
    jacobian_ik3d_init()
    java_class_init()
    java_class_wrapper_init()
    java_object_init()
    java_script_bridge_init()
    java_script_object_init()
    joint2d_init()
    joint3d_init()
    joint_limitation3d_init()
    joint_limitation_cone3d_init()
    kinematic_collision2d_init()
    kinematic_collision3d_init()
    label_init()
    label3d_init()
    label_settings_init()
    light2d_init()
    light3d_init()
    light_occluder2d_init()
    lightmap_gi_init()
    lightmap_gi_data_init()
    lightmap_probe_init()
    lightmapper_init()
    lightmapper_rd_init()
    limit_angular_velocity_modifier3d_init()
    line2d_init()
    line_base3d_init()
    line_edit_init()
    link_button_init()
    logger_init()
    look_at_modifier3d_init()
    main_loop_init()
    margin_container_init()
    marker2d_init()
    marker3d_init()
    marshalls_init()
    material_init()
    menu_bar_init()
    menu_button_init()
    mesh_init()
    mesh_convex_decomposition_settings_init()
    mesh_data_tool_init()
    mesh_instance2d_init()
    mesh_instance3d_init()
    mesh_library_init()
    mesh_texture_init()
    method_tweener_init()
    missing_node_init()
    missing_resource_init()
    mobile_vr_interface_init()
    modifier_bone_target3d_init()
    movie_writer_init()
    multi_mesh_init()
    multi_mesh_instance2d_init()
    multi_mesh_instance3d_init()
    multiplayer_api_init()
    multiplayer_api_extension_init()
    multiplayer_peer_init()
    multiplayer_peer_extension_init()
    multiplayer_spawner_init()
    multiplayer_synchronizer_init()
    mutex_init()
    native_menu_init()
    navigation_agent2d_init()
    navigation_agent3d_init()
    navigation_link2d_init()
    navigation_link3d_init()
    navigation_mesh_init()
    navigation_mesh_generator_init()
    navigation_mesh_source_geometry_data2d_init()
    navigation_mesh_source_geometry_data3d_init()
    navigation_obstacle2d_init()
    navigation_obstacle3d_init()
    navigation_path_query_parameters2d_init()
    navigation_path_query_parameters3d_init()
    navigation_path_query_result2d_init()
    navigation_path_query_result3d_init()
    navigation_polygon_init()
    navigation_region2d_init()
    navigation_region3d_init()
    navigation_server2d_init()
    navigation_server2d_manager_init()
    navigation_server3d_init()
    navigation_server3d_manager_init()
    nine_patch_rect_init()
    node_init()
    node2d_init()
    node3d_init()
    node3d_gizmo_init()
    noise_init()
    noise_texture2d_init()
    noise_texture3d_init()
    orm_material3d_init()
    os_init()
    object_init()
    occluder3d_init()
    occluder_instance3d_init()
    occluder_polygon2d_init()
    offline_multiplayer_peer_init()
    ogg_packet_sequence_init()
    ogg_packet_sequence_playback_init()
    omni_light3d_init()
    open_xrapi_extension_init()
    open_xr_action_init()
    open_xr_action_binding_modifier_init()
    open_xr_action_map_init()
    open_xr_action_set_init()
    open_xr_analog_threshold_modifier_init()
    open_xr_anchor_tracker_init()
    open_xr_android_thread_settings_extension_init()
    open_xr_binding_modifier_init()
    open_xr_binding_modifier_editor_init()
    open_xr_composition_layer_init()
    open_xr_composition_layer_cylinder_init()
    open_xr_composition_layer_equirect_init()
    open_xr_composition_layer_quad_init()
    open_xr_dpad_binding_modifier_init()
    open_xr_extension_wrapper_init()
    open_xr_extension_wrapper_extension_init()
    open_xr_foveated_inset_viewport_init()
    open_xr_frame_synthesis_extension_init()
    open_xr_future_extension_init()
    open_xr_future_result_init()
    open_xr_hand_init()
    open_xr_haptic_base_init()
    open_xr_haptic_vibration_init()
    open_xrip_binding_init()
    open_xrip_binding_modifier_init()
    open_xr_interaction_profile_init()
    open_xr_interaction_profile_editor_init()
    open_xr_interaction_profile_editor_base_init()
    open_xr_interaction_profile_metadata_init()
    open_xr_interface_init()
    open_xr_marker_tracker_init()
    open_xr_plane_tracker_init()
    open_xr_render_model_init()
    open_xr_render_model_extension_init()
    open_xr_render_model_manager_init()
    open_xr_spatial_anchor_capability_init()
    open_xr_spatial_capability_configuration_anchor_init()
    open_xr_spatial_capability_configuration_april_tag_init()
    open_xr_spatial_capability_configuration_aruco_init()
    open_xr_spatial_capability_configuration_base_header_init()
    open_xr_spatial_capability_configuration_micro_qr_code_init()
    open_xr_spatial_capability_configuration_plane_tracking_init()
    open_xr_spatial_capability_configuration_qr_code_init()
    open_xr_spatial_component_anchor_list_init()
    open_xr_spatial_component_bounded2d_list_init()
    open_xr_spatial_component_bounded3d_list_init()
    open_xr_spatial_component_data_init()
    open_xr_spatial_component_marker_list_init()
    open_xr_spatial_component_mesh2d_list_init()
    open_xr_spatial_component_mesh3d_list_init()
    open_xr_spatial_component_parent_list_init()
    open_xr_spatial_component_persistence_list_init()
    open_xr_spatial_component_plane_alignment_list_init()
    open_xr_spatial_component_plane_semantic_label_list_init()
    open_xr_spatial_component_polygon2d_list_init()
    open_xr_spatial_container_extension_init()
    open_xr_spatial_container_self_rendering_extension_init()
    open_xr_spatial_container_state_init()
    open_xr_spatial_context_persistence_config_init()
    open_xr_spatial_entity_extension_init()
    open_xr_spatial_entity_tracker_init()
    open_xr_spatial_marker_tracking_capability_init()
    open_xr_spatial_plane_tracking_capability_init()
    open_xr_spatial_query_result_data_init()
    open_xr_structure_base_init()
    open_xr_visibility_mask_init()
    optimized_translation_init()
    option_button_init()
    pck_packer_init()
    packed_data_container_init()
    packed_data_container_ref_init()
    packed_scene_init()
    packet_peer_init()
    packet_peer_dtls_init()
    packet_peer_extension_init()
    packet_peer_stream_init()
    packet_peer_udp_init()
    panel_init()
    panel_container_init()
    panorama_sky_material_init()
    parallax2d_init()
    parallax_background_init()
    parallax_layer_init()
    particle_process_material_init()
    path2d_init()
    path3d_init()
    path_follow2d_init()
    path_follow3d_init()
    performance_init()
    physical_bone2d_init()
    physical_bone3d_init()
    physical_bone_simulator3d_init()
    physical_sky_material_init()
    physics_body2d_init()
    physics_body3d_init()
    physics_cast_motion_result2d_init()
    physics_cast_motion_result3d_init()
    physics_collide_shape_result2d_init()
    physics_collide_shape_result3d_init()
    physics_direct_body_state2d_init()
    physics_direct_body_state2d_extension_init()
    physics_direct_body_state3d_init()
    physics_direct_body_state3d_extension_init()
    physics_direct_space_state2d_init()
    physics_direct_space_state2d_extension_init()
    physics_direct_space_state3d_init()
    physics_direct_space_state3d_extension_init()
    physics_get_rest_info_result2d_init()
    physics_get_rest_info_result3d_init()
    physics_intersect_point_result2d_init()
    physics_intersect_point_result3d_init()
    physics_intersect_ray_result2d_init()
    physics_intersect_ray_result3d_init()
    physics_intersect_shape_result2d_init()
    physics_intersect_shape_result3d_init()
    physics_material_init()
    physics_point_query_parameters2d_init()
    physics_point_query_parameters3d_init()
    physics_ray_query_parameters2d_init()
    physics_ray_query_parameters3d_init()
    physics_server2d_init()
    physics_server2d_extension_init()
    physics_server2d_manager_init()
    physics_server3d_init()
    physics_server3d_extension_init()
    physics_server3d_manager_init()
    physics_server3d_rendering_server_handler_init()
    physics_shape_query_parameters2d_init()
    physics_shape_query_parameters3d_init()
    physics_test_motion_parameters2d_init()
    physics_test_motion_parameters3d_init()
    physics_test_motion_result2d_init()
    physics_test_motion_result3d_init()
    pin_joint2d_init()
    pin_joint3d_init()
    placeholder_cubemap_init()
    placeholder_cubemap_array_init()
    placeholder_material_init()
    placeholder_mesh_init()
    placeholder_texture2d_init()
    placeholder_texture2d_array_init()
    placeholder_texture3d_init()
    placeholder_texture_layered_init()
    plane_mesh_init()
    point_light2d_init()
    point_mesh_init()
    polygon2d_init()
    polygon_occluder3d_init()
    polygon_path_finder_init()
    popup_init()
    popup_menu_init()
    popup_panel_init()
    portable_compressed_texture2d_init()
    primitive_mesh_init()
    prism_mesh_init()
    procedural_sky_material_init()
    progress_bar_init()
    project_settings_init()
    property_tweener_init()
    quad_mesh_init()
    quad_occluder3d_init()
    rd_acceleration_structure_geometry_init()
    rd_acceleration_structure_instance_init()
    rd_attachment_format_init()
    rd_framebuffer_pass_init()
    rd_hit_group_init()
    rd_pipeline_color_blend_state_init()
    rd_pipeline_color_blend_state_attachment_init()
    rd_pipeline_depth_stencil_state_init()
    rd_pipeline_multisample_state_init()
    rd_pipeline_rasterization_state_init()
    rd_pipeline_shader_init()
    rd_pipeline_specialization_constant_init()
    rd_sampler_state_init()
    rd_shader_file_init()
    rd_shader_spirv_init()
    rd_shader_source_init()
    rd_texture_format_init()
    rd_texture_view_init()
    rd_uniform_init()
    rd_vertex_attribute_init()
    random_number_generator_init()
    range_init()
    ray_cast2d_init()
    ray_cast3d_init()
    rectangle_shape2d_init()
    ref_counted_init()
    reference_rect_init()
    reflection_probe_init()
    reg_ex_init()
    reg_ex_match_init()
    remote_transform2d_init()
    remote_transform3d_init()
    render_data_init()
    render_data_extension_init()
    render_data_rd_init()
    render_scene_buffers_init()
    render_scene_buffers_configuration_init()
    render_scene_buffers_extension_init()
    render_scene_buffers_rd_init()
    render_scene_data_init()
    render_scene_data_extension_init()
    render_scene_data_rd_init()
    rendering_device_init()
    rendering_server_init()
    resource_init()
    resource_format_loader_init()
    resource_format_saver_init()
    resource_importer_init()
    resource_importer_bm_font_init()
    resource_importer_bit_map_init()
    resource_importer_csv_translation_init()
    resource_importer_dynamic_font_init()
    resource_importer_image_init()
    resource_importer_image_font_init()
    resource_importer_layered_texture_init()
    resource_importer_mp3_init()
    resource_importer_obj_init()
    resource_importer_ogg_vorbis_init()
    resource_importer_svg_init()
    resource_importer_scene_init()
    resource_importer_shader_file_init()
    resource_importer_streamed_texture_init()
    resource_importer_texture_init()
    resource_importer_texture_atlas_init()
    resource_importer_wav_init()
    resource_loader_init()
    resource_preloader_init()
    resource_saver_init()
    resource_uid_init()
    retarget_modifier3d_init()
    ribbon_trail_mesh_init()
    rich_text_effect_init()
    rich_text_label_init()
    rigid_body2d_init()
    rigid_body3d_init()
    root_motion_view_init()
    scene_multiplayer_init()
    scene_paint2d_editor_init()
    scene_replication_config_init()
    scene_state_init()
    scene_tree_init()
    scene_tree_timer_init()
    script_init()
    script_backtrace_init()
    script_create_dialog_init()
    script_editor_init()
    script_editor_base_init()
    script_extension_init()
    script_language_init()
    script_language_extension_init()
    scroll_bar_init()
    scroll_container_init()
    segment_shape2d_init()
    semaphore_init()
    separation_ray_shape2d_init()
    separation_ray_shape3d_init()
    separator_init()
    shader_init()
    shader_globals_override_init()
    shader_include_init()
    shader_include_db_init()
    shader_material_init()
    shape2d_init()
    shape3d_init()
    shape_cast2d_init()
    shape_cast3d_init()
    shortcut_init()
    skeleton2d_init()
    skeleton3d_init()
    skeleton_ik3d_init()
    skeleton_modification2d_init()
    skeleton_modification2dccdik_init()
    skeleton_modification2dfabrik_init()
    skeleton_modification2d_jiggle_init()
    skeleton_modification2d_look_at_init()
    skeleton_modification2d_physical_bones_init()
    skeleton_modification2d_stack_holder_init()
    skeleton_modification2d_two_bone_ik_init()
    skeleton_modification_stack2d_init()
    skeleton_modifier3d_init()
    skeleton_profile_init()
    skeleton_profile_humanoid_init()
    skin_init()
    skin_reference_init()
    sky_init()
    slider_init()
    slider_joint3d_init()
    socket_server_init()
    soft_body3d_init()
    sphere_mesh_init()
    sphere_occluder3d_init()
    sphere_shape3d_init()
    spin_box_init()
    spline_ik3d_init()
    split_container_init()
    spot_light3d_init()
    spring_arm3d_init()
    spring_bone_collision3d_init()
    spring_bone_collision_capsule3d_init()
    spring_bone_collision_plane3d_init()
    spring_bone_collision_sphere3d_init()
    spring_bone_simulator3d_init()
    sprite2d_init()
    sprite3d_init()
    sprite_base3d_init()
    sprite_frames_init()
    standard_material3d_init()
    static_body2d_init()
    static_body3d_init()
    status_indicator_init()
    stream_peer_init()
    stream_peer_buffer_init()
    stream_peer_extension_init()
    stream_peer_gzip_init()
    stream_peer_socket_init()
    stream_peer_tcp_init()
    stream_peer_tls_init()
    stream_peer_uds_init()
    streamed_texture2d_init()
    style_box_init()
    style_box_empty_init()
    style_box_flat_init()
    style_box_line_init()
    style_box_texture_init()
    sub_viewport_init()
    sub_viewport_container_init()
    subtween_tweener_init()
    surface_tool_init()
    syntax_highlighter_init()
    system_font_init()
    tcp_server_init()
    tls_options_init()
    tab_bar_init()
    tab_container_init()
    text_edit_init()
    text_line_init()
    text_mesh_init()
    text_paragraph_init()
    text_server_init()
    text_server_advanced_init()
    text_server_dummy_init()
    text_server_extension_init()
    text_server_manager_init()
    texture_init()
    texture2d_init()
    texture2d_array_init()
    texture2d_array_rd_init()
    texture2drd_init()
    texture3d_init()
    texture3drd_init()
    texture_button_init()
    texture_cubemap_array_rd_init()
    texture_cubemap_rd_init()
    texture_layered_init()
    texture_layered_rd_init()
    texture_progress_bar_init()
    texture_rect_init()
    texture_streaming_init()
    theme_init()
    theme_db_init()
    thread_init()
    tile_data_init()
    tile_map_init()
    tile_map_layer_init()
    tile_map_pattern_init()
    tile_set_init()
    tile_set_atlas_source_init()
    tile_set_scenes_collection_source_init()
    tile_set_source_init()
    time_init()
    timer_init()
    torus_mesh_init()
    touch_screen_button_init()
    trail3d_init()
    translation_init()
    translation_domain_init()
    translation_server_init()
    tree_init()
    tree_item_init()
    triangle_mesh_init()
    tube_trail_mesh_init()
    tween_init()
    tweener_init()
    two_bone_ik3d_init()
    udp_server_init()
    uds_server_init()
    upnp_init()
    upnp_device_init()
    undo_redo_init()
    uniform_set_cache_rd_init()
    v_box_container_init()
    v_flow_container_init()
    v_scroll_bar_init()
    v_separator_init()
    v_slider_init()
    v_split_container_init()
    vehicle_body3d_init()
    vehicle_wheel3d_init()
    video_stream_init()
    video_stream_playback_init()
    video_stream_player_init()
    video_stream_theora_init()
    viewport_init()
    viewport_texture_init()
    virtual_joystick_init()
    visible_on_screen_enabler2d_init()
    visible_on_screen_enabler3d_init()
    visible_on_screen_notifier2d_init()
    visible_on_screen_notifier3d_init()
    visual_instance3d_init()
    visual_shader_init()
    visual_shader_group_init()
    visual_shader_node_init()
    visual_shader_node_billboard_init()
    visual_shader_node_boolean_constant_init()
    visual_shader_node_boolean_parameter_init()
    visual_shader_node_clamp_init()
    visual_shader_node_color_constant_init()
    visual_shader_node_color_func_init()
    visual_shader_node_color_op_init()
    visual_shader_node_color_parameter_init()
    visual_shader_node_comment_init()
    visual_shader_node_compare_init()
    visual_shader_node_constant_init()
    visual_shader_node_cubemap_init()
    visual_shader_node_cubemap_parameter_init()
    visual_shader_node_curve_texture_init()
    visual_shader_node_curve_xyz_texture_init()
    visual_shader_node_custom_init()
    visual_shader_node_derivative_func_init()
    visual_shader_node_determinant_init()
    visual_shader_node_distance_fade_init()
    visual_shader_node_dot_product_init()
    visual_shader_node_expression_init()
    visual_shader_node_face_forward_init()
    visual_shader_node_float_constant_init()
    visual_shader_node_float_func_init()
    visual_shader_node_float_op_init()
    visual_shader_node_float_parameter_init()
    visual_shader_node_frame_init()
    visual_shader_node_fresnel_init()
    visual_shader_node_global_expression_init()
    visual_shader_node_group_init()
    visual_shader_node_group_base_init()
    visual_shader_node_group_input_init()
    visual_shader_node_group_output_init()
    visual_shader_node_if_init()
    visual_shader_node_input_init()
    visual_shader_node_int_constant_init()
    visual_shader_node_int_func_init()
    visual_shader_node_int_op_init()
    visual_shader_node_int_parameter_init()
    visual_shader_node_is_init()
    visual_shader_node_linear_scene_depth_init()
    visual_shader_node_mix_init()
    visual_shader_node_multiply_add_init()
    visual_shader_node_outer_product_init()
    visual_shader_node_output_init()
    visual_shader_node_parameter_init()
    visual_shader_node_parameter_ref_init()
    visual_shader_node_particle_accelerator_init()
    visual_shader_node_particle_box_emitter_init()
    visual_shader_node_particle_cone_velocity_init()
    visual_shader_node_particle_emit_init()
    visual_shader_node_particle_emitter_init()
    visual_shader_node_particle_mesh_emitter_init()
    visual_shader_node_particle_multiply_by_axis_angle_init()
    visual_shader_node_particle_output_init()
    visual_shader_node_particle_randomness_init()
    visual_shader_node_particle_ring_emitter_init()
    visual_shader_node_particle_sphere_emitter_init()
    visual_shader_node_proximity_fade_init()
    visual_shader_node_random_range_init()
    visual_shader_node_remap_init()
    visual_shader_node_reroute_init()
    visual_shader_node_resizable_base_init()
    visual_shader_node_rotation_by_axis_init()
    visual_shader_node_sdf_raymarch_init()
    visual_shader_node_sdf_to_screen_uv_init()
    visual_shader_node_sample3d_init()
    visual_shader_node_screen_normal_world_space_init()
    visual_shader_node_screen_uv_to_sdf_init()
    visual_shader_node_smooth_step_init()
    visual_shader_node_step_init()
    visual_shader_node_switch_init()
    visual_shader_node_texture_init()
    visual_shader_node_texture2d_array_init()
    visual_shader_node_texture2d_array_parameter_init()
    visual_shader_node_texture2d_parameter_init()
    visual_shader_node_texture3d_init()
    visual_shader_node_texture3d_parameter_init()
    visual_shader_node_texture_parameter_init()
    visual_shader_node_texture_parameter_triplanar_init()
    visual_shader_node_texture_sdf_init()
    visual_shader_node_texture_sdf_normal_init()
    visual_shader_node_transform_compose_init()
    visual_shader_node_transform_constant_init()
    visual_shader_node_transform_decompose_init()
    visual_shader_node_transform_func_init()
    visual_shader_node_transform_op_init()
    visual_shader_node_transform_parameter_init()
    visual_shader_node_transform_vec_mult_init()
    visual_shader_node_u_int_constant_init()
    visual_shader_node_u_int_func_init()
    visual_shader_node_u_int_op_init()
    visual_shader_node_u_int_parameter_init()
    visual_shader_node_uv_func_init()
    visual_shader_node_uv_polar_coord_init()
    visual_shader_node_varying_init()
    visual_shader_node_varying_getter_init()
    visual_shader_node_varying_setter_init()
    visual_shader_node_vec2_constant_init()
    visual_shader_node_vec2_parameter_init()
    visual_shader_node_vec3_constant_init()
    visual_shader_node_vec3_parameter_init()
    visual_shader_node_vec4_constant_init()
    visual_shader_node_vec4_parameter_init()
    visual_shader_node_vector_base_init()
    visual_shader_node_vector_compose_init()
    visual_shader_node_vector_decompose_init()
    visual_shader_node_vector_distance_init()
    visual_shader_node_vector_func_init()
    visual_shader_node_vector_len_init()
    visual_shader_node_vector_op_init()
    visual_shader_node_vector_refract_init()
    visual_shader_node_world_position_from_depth_init()
    voxel_gi_init()
    voxel_gi_data_init()
    weak_ref_init()
    web_rtc_data_channel_init()
    web_rtc_data_channel_extension_init()
    web_rtc_multiplayer_peer_init()
    web_rtc_peer_connection_init()
    web_rtc_peer_connection_extension_init()
    web_socket_multiplayer_peer_init()
    web_socket_peer_init()
    web_xr_interface_init()
    window_init()
    worker_thread_pool_init()
    world2d_init()
    world3d_init()
    world_boundary_shape2d_init()
    world_boundary_shape3d_init()
    world_environment_init()
    x509_certificate_init()
    xml_parser_init()
    xr_anchor3d_init()
    xr_body_modifier3d_init()
    xr_body_tracker_init()
    xr_camera3d_init()
    xr_controller3d_init()
    xr_controller_tracker_init()
    xr_face_modifier3d_init()
    xr_face_tracker_init()
    xr_hand_modifier3d_init()
    xr_hand_tracker_init()
    xr_interface_init()
    xr_interface_extension_init()
    xr_node3d_init()
    xr_origin3d_init()
    xr_pose_init()
    xr_positional_tracker_init()
    xr_server_init()
    xr_tracker_init()
    xrvrs_init()
    zip_packer_init()
    zip_reader_init()
}

gd_sin :: proc "contextless" (
    angle_rad_: f64,
) -> (ret: f64) {
    angle_rad_ := angle_rad_
    args := []__bindgen_gde.TypePtr {
        &angle_rad_,
    }
    __sin_ptr(&ret, raw_data(args), len(args))
    return
}

gd_cos :: proc "contextless" (
    angle_rad_: f64,
) -> (ret: f64) {
    angle_rad_ := angle_rad_
    args := []__bindgen_gde.TypePtr {
        &angle_rad_,
    }
    __cos_ptr(&ret, raw_data(args), len(args))
    return
}

gd_tan :: proc "contextless" (
    angle_rad_: f64,
) -> (ret: f64) {
    angle_rad_ := angle_rad_
    args := []__bindgen_gde.TypePtr {
        &angle_rad_,
    }
    __tan_ptr(&ret, raw_data(args), len(args))
    return
}

gd_sinh :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __sinh_ptr(&ret, raw_data(args), len(args))
    return
}

gd_cosh :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __cosh_ptr(&ret, raw_data(args), len(args))
    return
}

gd_tanh :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __tanh_ptr(&ret, raw_data(args), len(args))
    return
}

gd_asin :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __asin_ptr(&ret, raw_data(args), len(args))
    return
}

gd_acos :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __acos_ptr(&ret, raw_data(args), len(args))
    return
}

gd_atan :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __atan_ptr(&ret, raw_data(args), len(args))
    return
}

gd_atan2 :: proc "contextless" (
    y_: f64,
    x_: f64,
) -> (ret: f64) {
    y_ := y_
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &y_,
        &x_,
    }
    __atan2_ptr(&ret, raw_data(args), len(args))
    return
}

gd_asinh :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __asinh_ptr(&ret, raw_data(args), len(args))
    return
}

gd_acosh :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __acosh_ptr(&ret, raw_data(args), len(args))
    return
}

gd_atanh :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __atanh_ptr(&ret, raw_data(args), len(args))
    return
}

gd_sqrt :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __sqrt_ptr(&ret, raw_data(args), len(args))
    return
}

gd_fmod :: proc "contextless" (
    x_: f64,
    y_: f64,
) -> (ret: f64) {
    x_ := x_
    y_ := y_
    args := []__bindgen_gde.TypePtr {
        &x_,
        &y_,
    }
    __fmod_ptr(&ret, raw_data(args), len(args))
    return
}

gd_fposmod :: proc "contextless" (
    x_: f64,
    y_: f64,
) -> (ret: f64) {
    x_ := x_
    y_ := y_
    args := []__bindgen_gde.TypePtr {
        &x_,
        &y_,
    }
    __fposmod_ptr(&ret, raw_data(args), len(args))
    return
}

gd_posmod :: proc "contextless" (
    x_: Int,
    y_: Int,
) -> (ret: Int) {
    x_ := x_
    y_ := y_
    args := []__bindgen_gde.TypePtr {
        &x_,
        &y_,
    }
    __posmod_ptr(&ret, raw_data(args), len(args))
    return
}

gd_floor :: proc "contextless" (
    x_: Variant,
) -> (ret: Variant) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __floor_ptr(&ret, raw_data(args), len(args))
    return
}

gd_floorf :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __floorf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_floori :: proc "contextless" (
    x_: f64,
) -> (ret: Int) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __floori_ptr(&ret, raw_data(args), len(args))
    return
}

gd_ceil :: proc "contextless" (
    x_: Variant,
) -> (ret: Variant) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __ceil_ptr(&ret, raw_data(args), len(args))
    return
}

gd_ceilf :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __ceilf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_ceili :: proc "contextless" (
    x_: f64,
) -> (ret: Int) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __ceili_ptr(&ret, raw_data(args), len(args))
    return
}

gd_round :: proc "contextless" (
    x_: Variant,
) -> (ret: Variant) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __round_ptr(&ret, raw_data(args), len(args))
    return
}

gd_roundf :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __roundf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_roundi :: proc "contextless" (
    x_: f64,
) -> (ret: Int) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __roundi_ptr(&ret, raw_data(args), len(args))
    return
}

gd_abs :: proc "contextless" (
    x_: Variant,
) -> (ret: Variant) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __abs_ptr(&ret, raw_data(args), len(args))
    return
}

gd_absf :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __absf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_absi :: proc "contextless" (
    x_: Int,
) -> (ret: Int) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __absi_ptr(&ret, raw_data(args), len(args))
    return
}

gd_sign :: proc "contextless" (
    x_: Variant,
) -> (ret: Variant) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __sign_ptr(&ret, raw_data(args), len(args))
    return
}

gd_signf :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __signf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_signi :: proc "contextless" (
    x_: Int,
) -> (ret: Int) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __signi_ptr(&ret, raw_data(args), len(args))
    return
}

gd_snapped :: proc "contextless" (
    x_: Variant,
    step_: Variant,
) -> (ret: Variant) {
    x_ := x_
    step_ := step_
    args := []__bindgen_gde.TypePtr {
        &x_,
        &step_,
    }
    __snapped_ptr(&ret, raw_data(args), len(args))
    return
}

gd_snappedf :: proc "contextless" (
    x_: f64,
    step_: f64,
) -> (ret: f64) {
    x_ := x_
    step_ := step_
    args := []__bindgen_gde.TypePtr {
        &x_,
        &step_,
    }
    __snappedf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_snappedi :: proc "contextless" (
    x_: f64,
    step_: Int,
) -> (ret: Int) {
    x_ := x_
    step_ := step_
    args := []__bindgen_gde.TypePtr {
        &x_,
        &step_,
    }
    __snappedi_ptr(&ret, raw_data(args), len(args))
    return
}

gd_pow :: proc "contextless" (
    base_: f64,
    exp_: f64,
) -> (ret: f64) {
    base_ := base_
    exp_ := exp_
    args := []__bindgen_gde.TypePtr {
        &base_,
        &exp_,
    }
    __pow_ptr(&ret, raw_data(args), len(args))
    return
}

gd_log :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __log_ptr(&ret, raw_data(args), len(args))
    return
}

gd_exp :: proc "contextless" (
    x_: f64,
) -> (ret: f64) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __exp_ptr(&ret, raw_data(args), len(args))
    return
}

gd_is_nan :: proc "contextless" (
    x_: f64,
) -> (ret: Bool) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __is_nan_ptr(&ret, raw_data(args), len(args))
    return
}

gd_is_inf :: proc "contextless" (
    x_: f64,
) -> (ret: Bool) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __is_inf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_is_equal_approx :: proc "contextless" (
    a_: f64,
    b_: f64,
) -> (ret: Bool) {
    a_ := a_
    b_ := b_
    args := []__bindgen_gde.TypePtr {
        &a_,
        &b_,
    }
    __is_equal_approx_ptr(&ret, raw_data(args), len(args))
    return
}

gd_is_zero_approx :: proc "contextless" (
    x_: f64,
) -> (ret: Bool) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __is_zero_approx_ptr(&ret, raw_data(args), len(args))
    return
}

gd_is_finite :: proc "contextless" (
    x_: f64,
) -> (ret: Bool) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __is_finite_ptr(&ret, raw_data(args), len(args))
    return
}

gd_ease :: proc "contextless" (
    x_: f64,
    curve_: f64,
) -> (ret: f64) {
    x_ := x_
    curve_ := curve_
    args := []__bindgen_gde.TypePtr {
        &x_,
        &curve_,
    }
    __ease_ptr(&ret, raw_data(args), len(args))
    return
}

gd_step_decimals :: proc "contextless" (
    x_: f64,
) -> (ret: Int) {
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &x_,
    }
    __step_decimals_ptr(&ret, raw_data(args), len(args))
    return
}

gd_lerp :: proc "contextless" (
    from_: Variant,
    to_: Variant,
    weight_: Variant,
) -> (ret: Variant) {
    from_ := from_
    to_ := to_
    weight_ := weight_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &weight_,
    }
    __lerp_ptr(&ret, raw_data(args), len(args))
    return
}

gd_lerpf :: proc "contextless" (
    from_: f64,
    to_: f64,
    weight_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    weight_ := weight_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &weight_,
    }
    __lerpf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_cubic_interpolate :: proc "contextless" (
    from_: f64,
    to_: f64,
    pre_: f64,
    post_: f64,
    weight_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    pre_ := pre_
    post_ := post_
    weight_ := weight_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &pre_,
        &post_,
        &weight_,
    }
    __cubic_interpolate_ptr(&ret, raw_data(args), len(args))
    return
}

gd_cubic_interpolate_angle :: proc "contextless" (
    from_: f64,
    to_: f64,
    pre_: f64,
    post_: f64,
    weight_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    pre_ := pre_
    post_ := post_
    weight_ := weight_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &pre_,
        &post_,
        &weight_,
    }
    __cubic_interpolate_angle_ptr(&ret, raw_data(args), len(args))
    return
}

gd_cubic_interpolate_in_time :: proc "contextless" (
    from_: f64,
    to_: f64,
    pre_: f64,
    post_: f64,
    weight_: f64,
    to_t_: f64,
    pre_t_: f64,
    post_t_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    pre_ := pre_
    post_ := post_
    weight_ := weight_
    to_t_ := to_t_
    pre_t_ := pre_t_
    post_t_ := post_t_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &pre_,
        &post_,
        &weight_,
        &to_t_,
        &pre_t_,
        &post_t_,
    }
    __cubic_interpolate_in_time_ptr(&ret, raw_data(args), len(args))
    return
}

gd_cubic_interpolate_angle_in_time :: proc "contextless" (
    from_: f64,
    to_: f64,
    pre_: f64,
    post_: f64,
    weight_: f64,
    to_t_: f64,
    pre_t_: f64,
    post_t_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    pre_ := pre_
    post_ := post_
    weight_ := weight_
    to_t_ := to_t_
    pre_t_ := pre_t_
    post_t_ := post_t_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &pre_,
        &post_,
        &weight_,
        &to_t_,
        &pre_t_,
        &post_t_,
    }
    __cubic_interpolate_angle_in_time_ptr(&ret, raw_data(args), len(args))
    return
}

gd_bezier_interpolate :: proc "contextless" (
    start_: f64,
    control_1_: f64,
    control_2_: f64,
    end_: f64,
    t_: f64,
) -> (ret: f64) {
    start_ := start_
    control_1_ := control_1_
    control_2_ := control_2_
    end_ := end_
    t_ := t_
    args := []__bindgen_gde.TypePtr {
        &start_,
        &control_1_,
        &control_2_,
        &end_,
        &t_,
    }
    __bezier_interpolate_ptr(&ret, raw_data(args), len(args))
    return
}

gd_bezier_derivative :: proc "contextless" (
    start_: f64,
    control_1_: f64,
    control_2_: f64,
    end_: f64,
    t_: f64,
) -> (ret: f64) {
    start_ := start_
    control_1_ := control_1_
    control_2_ := control_2_
    end_ := end_
    t_ := t_
    args := []__bindgen_gde.TypePtr {
        &start_,
        &control_1_,
        &control_2_,
        &end_,
        &t_,
    }
    __bezier_derivative_ptr(&ret, raw_data(args), len(args))
    return
}

gd_angle_difference :: proc "contextless" (
    from_: f64,
    to_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
    }
    __angle_difference_ptr(&ret, raw_data(args), len(args))
    return
}

gd_lerp_angle :: proc "contextless" (
    from_: f64,
    to_: f64,
    weight_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    weight_ := weight_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &weight_,
    }
    __lerp_angle_ptr(&ret, raw_data(args), len(args))
    return
}

gd_inverse_lerp :: proc "contextless" (
    from_: f64,
    to_: f64,
    weight_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    weight_ := weight_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &weight_,
    }
    __inverse_lerp_ptr(&ret, raw_data(args), len(args))
    return
}

gd_remap :: proc "contextless" (
    value_: f64,
    istart_: f64,
    istop_: f64,
    ostart_: f64,
    ostop_: f64,
) -> (ret: f64) {
    value_ := value_
    istart_ := istart_
    istop_ := istop_
    ostart_ := ostart_
    ostop_ := ostop_
    args := []__bindgen_gde.TypePtr {
        &value_,
        &istart_,
        &istop_,
        &ostart_,
        &ostop_,
    }
    __remap_ptr(&ret, raw_data(args), len(args))
    return
}

gd_smoothstep :: proc "contextless" (
    from_: f64,
    to_: f64,
    x_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    x_ := x_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &x_,
    }
    __smoothstep_ptr(&ret, raw_data(args), len(args))
    return
}

gd_move_toward :: proc "contextless" (
    from_: f64,
    to_: f64,
    delta_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    delta_ := delta_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &delta_,
    }
    __move_toward_ptr(&ret, raw_data(args), len(args))
    return
}

gd_rotate_toward :: proc "contextless" (
    from_: f64,
    to_: f64,
    delta_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    delta_ := delta_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
        &delta_,
    }
    __rotate_toward_ptr(&ret, raw_data(args), len(args))
    return
}

gd_deg_to_rad :: proc "contextless" (
    deg_: f64,
) -> (ret: f64) {
    deg_ := deg_
    args := []__bindgen_gde.TypePtr {
        &deg_,
    }
    __deg_to_rad_ptr(&ret, raw_data(args), len(args))
    return
}

gd_rad_to_deg :: proc "contextless" (
    rad_: f64,
) -> (ret: f64) {
    rad_ := rad_
    args := []__bindgen_gde.TypePtr {
        &rad_,
    }
    __rad_to_deg_ptr(&ret, raw_data(args), len(args))
    return
}

gd_linear_to_db :: proc "contextless" (
    lin_: f64,
) -> (ret: f64) {
    lin_ := lin_
    args := []__bindgen_gde.TypePtr {
        &lin_,
    }
    __linear_to_db_ptr(&ret, raw_data(args), len(args))
    return
}

gd_db_to_linear :: proc "contextless" (
    db_: f64,
) -> (ret: f64) {
    db_ := db_
    args := []__bindgen_gde.TypePtr {
        &db_,
    }
    __db_to_linear_ptr(&ret, raw_data(args), len(args))
    return
}

gd_wrap :: proc "contextless" (
    value_: Variant,
    min_: Variant,
    max_: Variant,
) -> (ret: Variant) {
    value_ := value_
    min_ := min_
    max_ := max_
    args := []__bindgen_gde.TypePtr {
        &value_,
        &min_,
        &max_,
    }
    __wrap_ptr(&ret, raw_data(args), len(args))
    return
}

gd_wrapi :: proc "contextless" (
    value_: Int,
    min_: Int,
    max_: Int,
) -> (ret: Int) {
    value_ := value_
    min_ := min_
    max_ := max_
    args := []__bindgen_gde.TypePtr {
        &value_,
        &min_,
        &max_,
    }
    __wrapi_ptr(&ret, raw_data(args), len(args))
    return
}

gd_wrapf :: proc "contextless" (
    value_: f64,
    min_: f64,
    max_: f64,
) -> (ret: f64) {
    value_ := value_
    min_ := min_
    max_ := max_
    args := []__bindgen_gde.TypePtr {
        &value_,
        &min_,
        &max_,
    }
    __wrapf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_max :: proc "contextless" (
    arg1_: Variant,
    arg2_: Variant,
) -> (ret: Variant) {
    arg1_ := arg1_
    arg2_ := arg2_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
        &arg2_,
    }
    __max_ptr(&ret, raw_data(args), len(args))
    return
}

gd_maxi :: proc "contextless" (
    a_: Int,
    b_: Int,
) -> (ret: Int) {
    a_ := a_
    b_ := b_
    args := []__bindgen_gde.TypePtr {
        &a_,
        &b_,
    }
    __maxi_ptr(&ret, raw_data(args), len(args))
    return
}

gd_maxf :: proc "contextless" (
    a_: f64,
    b_: f64,
) -> (ret: f64) {
    a_ := a_
    b_ := b_
    args := []__bindgen_gde.TypePtr {
        &a_,
        &b_,
    }
    __maxf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_min :: proc "contextless" (
    arg1_: Variant,
    arg2_: Variant,
) -> (ret: Variant) {
    arg1_ := arg1_
    arg2_ := arg2_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
        &arg2_,
    }
    __min_ptr(&ret, raw_data(args), len(args))
    return
}

gd_mini :: proc "contextless" (
    a_: Int,
    b_: Int,
) -> (ret: Int) {
    a_ := a_
    b_ := b_
    args := []__bindgen_gde.TypePtr {
        &a_,
        &b_,
    }
    __mini_ptr(&ret, raw_data(args), len(args))
    return
}

gd_minf :: proc "contextless" (
    a_: f64,
    b_: f64,
) -> (ret: f64) {
    a_ := a_
    b_ := b_
    args := []__bindgen_gde.TypePtr {
        &a_,
        &b_,
    }
    __minf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_clamp :: proc "contextless" (
    value_: Variant,
    min_: Variant,
    max_: Variant,
) -> (ret: Variant) {
    value_ := value_
    min_ := min_
    max_ := max_
    args := []__bindgen_gde.TypePtr {
        &value_,
        &min_,
        &max_,
    }
    __clamp_ptr(&ret, raw_data(args), len(args))
    return
}

gd_clampi :: proc "contextless" (
    value_: Int,
    min_: Int,
    max_: Int,
) -> (ret: Int) {
    value_ := value_
    min_ := min_
    max_ := max_
    args := []__bindgen_gde.TypePtr {
        &value_,
        &min_,
        &max_,
    }
    __clampi_ptr(&ret, raw_data(args), len(args))
    return
}

gd_clampf :: proc "contextless" (
    value_: f64,
    min_: f64,
    max_: f64,
) -> (ret: f64) {
    value_ := value_
    min_ := min_
    max_ := max_
    args := []__bindgen_gde.TypePtr {
        &value_,
        &min_,
        &max_,
    }
    __clampf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_nearest_po2 :: proc "contextless" (
    value_: Int,
) -> (ret: Int) {
    value_ := value_
    args := []__bindgen_gde.TypePtr {
        &value_,
    }
    __nearest_po2_ptr(&ret, raw_data(args), len(args))
    return
}

gd_pingpong :: proc "contextless" (
    value_: f64,
    length_: f64,
) -> (ret: f64) {
    value_ := value_
    length_ := length_
    args := []__bindgen_gde.TypePtr {
        &value_,
        &length_,
    }
    __pingpong_ptr(&ret, raw_data(args), len(args))
    return
}

gd_randomize :: proc "contextless" (
) {
    args := []__bindgen_gde.TypePtr {
    }
    __randomize_ptr(nil, raw_data(args), len(args))
}

gd_randi :: proc "contextless" (
) -> (ret: Int) {
    args := []__bindgen_gde.TypePtr {
    }
    __randi_ptr(&ret, raw_data(args), len(args))
    return
}

gd_randf :: proc "contextless" (
) -> (ret: f64) {
    args := []__bindgen_gde.TypePtr {
    }
    __randf_ptr(&ret, raw_data(args), len(args))
    return
}

gd_randi_range :: proc "contextless" (
    from_: Int,
    to_: Int,
) -> (ret: Int) {
    from_ := from_
    to_ := to_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
    }
    __randi_range_ptr(&ret, raw_data(args), len(args))
    return
}

gd_randf_range :: proc "contextless" (
    from_: f64,
    to_: f64,
) -> (ret: f64) {
    from_ := from_
    to_ := to_
    args := []__bindgen_gde.TypePtr {
        &from_,
        &to_,
    }
    __randf_range_ptr(&ret, raw_data(args), len(args))
    return
}

gd_randfn :: proc "contextless" (
    mean_: f64,
    deviation_: f64,
) -> (ret: f64) {
    mean_ := mean_
    deviation_ := deviation_
    args := []__bindgen_gde.TypePtr {
        &mean_,
        &deviation_,
    }
    __randfn_ptr(&ret, raw_data(args), len(args))
    return
}

gd_seed :: proc "contextless" (
    base_: Int,
) {
    base_ := base_
    args := []__bindgen_gde.TypePtr {
        &base_,
    }
    __seed_ptr(nil, raw_data(args), len(args))
}

gd_rand_from_seed :: proc "contextless" (
    seed_: Int,
) -> (ret: Packed_Int64_Array) {
    seed_ := seed_
    args := []__bindgen_gde.TypePtr {
        &seed_,
    }
    __rand_from_seed_ptr(&ret, raw_data(args), len(args))
    return
}

gd_weakref :: proc "contextless" (
    obj_: Variant,
) -> (ret: Variant) {
    obj_ := obj_
    args := []__bindgen_gde.TypePtr {
        &obj_,
    }
    __weakref_ptr(&ret, raw_data(args), len(args))
    return
}

gd_typeof :: proc "contextless" (
    variable_: Variant,
) -> (ret: Int) {
    variable_ := variable_
    args := []__bindgen_gde.TypePtr {
        &variable_,
    }
    __typeof_ptr(&ret, raw_data(args), len(args))
    return
}

gd_type_convert :: proc "contextless" (
    variant_: Variant,
    type_: Int,
) -> (ret: Variant) {
    variant_ := variant_
    type_ := type_
    args := []__bindgen_gde.TypePtr {
        &variant_,
        &type_,
    }
    __type_convert_ptr(&ret, raw_data(args), len(args))
    return
}

gd_str :: proc "contextless" (
    arg1_: Variant,
) -> (ret: String) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __str_ptr(&ret, raw_data(args), len(args))
    return
}

gd_error_string :: proc "contextless" (
    error_: Int,
) -> (ret: String) {
    error_ := error_
    args := []__bindgen_gde.TypePtr {
        &error_,
    }
    __error_string_ptr(&ret, raw_data(args), len(args))
    return
}

gd_type_string :: proc "contextless" (
    type_: Int,
) -> (ret: String) {
    type_ := type_
    args := []__bindgen_gde.TypePtr {
        &type_,
    }
    __type_string_ptr(&ret, raw_data(args), len(args))
    return
}

gd_print :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __print_ptr(nil, raw_data(args), len(args))
}

gd_print_rich :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __print_rich_ptr(nil, raw_data(args), len(args))
}

gd_printerr :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __printerr_ptr(nil, raw_data(args), len(args))
}

gd_printt :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __printt_ptr(nil, raw_data(args), len(args))
}

gd_prints :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __prints_ptr(nil, raw_data(args), len(args))
}

gd_printraw :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __printraw_ptr(nil, raw_data(args), len(args))
}

gd_print_verbose :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __print_verbose_ptr(nil, raw_data(args), len(args))
}

gd_push_error :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __push_error_ptr(nil, raw_data(args), len(args))
}

gd_push_warning :: proc "contextless" (
    arg1_: Variant,
) {
    arg1_ := arg1_
    args := []__bindgen_gde.TypePtr {
        &arg1_,
    }
    __push_warning_ptr(nil, raw_data(args), len(args))
}

gd_var_to_str :: proc "contextless" (
    variable_: Variant,
) -> (ret: String) {
    variable_ := variable_
    args := []__bindgen_gde.TypePtr {
        &variable_,
    }
    __var_to_str_ptr(&ret, raw_data(args), len(args))
    return
}

gd_str_to_var :: proc "contextless" (
    string_: String,
) -> (ret: Variant) {
    string_ := string_
    args := []__bindgen_gde.TypePtr {
        &string_,
    }
    __str_to_var_ptr(&ret, raw_data(args), len(args))
    return
}

gd_var_to_bytes :: proc "contextless" (
    variable_: Variant,
) -> (ret: Packed_Byte_Array) {
    variable_ := variable_
    args := []__bindgen_gde.TypePtr {
        &variable_,
    }
    __var_to_bytes_ptr(&ret, raw_data(args), len(args))
    return
}

gd_bytes_to_var :: proc "contextless" (
    bytes_: Packed_Byte_Array,
) -> (ret: Variant) {
    bytes_ := bytes_
    args := []__bindgen_gde.TypePtr {
        &bytes_,
    }
    __bytes_to_var_ptr(&ret, raw_data(args), len(args))
    return
}

gd_var_to_bytes_with_objects :: proc "contextless" (
    variable_: Variant,
) -> (ret: Packed_Byte_Array) {
    variable_ := variable_
    args := []__bindgen_gde.TypePtr {
        &variable_,
    }
    __var_to_bytes_with_objects_ptr(&ret, raw_data(args), len(args))
    return
}

gd_bytes_to_var_with_objects :: proc "contextless" (
    bytes_: Packed_Byte_Array,
) -> (ret: Variant) {
    bytes_ := bytes_
    args := []__bindgen_gde.TypePtr {
        &bytes_,
    }
    __bytes_to_var_with_objects_ptr(&ret, raw_data(args), len(args))
    return
}

gd_hash :: proc "contextless" (
    variable_: Variant,
) -> (ret: Int) {
    variable_ := variable_
    args := []__bindgen_gde.TypePtr {
        &variable_,
    }
    __hash_ptr(&ret, raw_data(args), len(args))
    return
}

gd_instance_from_id :: proc "contextless" (
    instance_id_: Int,
) -> (ret: Object) {
    instance_id_ := instance_id_
    args := []__bindgen_gde.TypePtr {
        &instance_id_,
    }
    __instance_from_id_ptr(&ret, raw_data(args), len(args))
    return
}

gd_is_instance_id_valid :: proc "contextless" (
    id_: Int,
) -> (ret: Bool) {
    id_ := id_
    args := []__bindgen_gde.TypePtr {
        &id_,
    }
    __is_instance_id_valid_ptr(&ret, raw_data(args), len(args))
    return
}

gd_is_instance_valid :: proc "contextless" (
    instance_: Variant,
) -> (ret: Bool) {
    instance_ := instance_
    args := []__bindgen_gde.TypePtr {
        &instance_,
    }
    __is_instance_valid_ptr(&ret, raw_data(args), len(args))
    return
}

gd_rid_allocate_id :: proc "contextless" (
) -> (ret: Int) {
    args := []__bindgen_gde.TypePtr {
    }
    __rid_allocate_id_ptr(&ret, raw_data(args), len(args))
    return
}

gd_rid_from_int64 :: proc "contextless" (
    base_: Int,
) -> (ret: Rid) {
    base_ := base_
    args := []__bindgen_gde.TypePtr {
        &base_,
    }
    __rid_from_int64_ptr(&ret, raw_data(args), len(args))
    return
}

gd_is_same :: proc "contextless" (
    a_: Variant,
    b_: Variant,
) -> (ret: Bool) {
    a_ := a_
    b_ := b_
    args := []__bindgen_gde.TypePtr {
        &a_,
        &b_,
    }
    __is_same_ptr(&ret, raw_data(args), len(args))
    return
}


singleton_performance :: proc "contextless" () -> Performance {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Performance_name)
    }

    return cast(Performance)__ptr
}
singleton_engine :: proc "contextless" () -> Engine {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Engine_name)
    }

    return cast(Engine)__ptr
}
singleton_project_settings :: proc "contextless" () -> Project_Settings {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Project_Settings_name)
    }

    return cast(Project_Settings)__ptr
}
singleton_os :: proc "contextless" () -> Os {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Os_name)
    }

    return cast(Os)__ptr
}
singleton_time :: proc "contextless" () -> Time {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Time_name)
    }

    return cast(Time)__ptr
}
singleton_class_db :: proc "contextless" () -> Class_Db {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Class_Db_name)
    }

    return cast(Class_Db)__ptr
}
singleton_text_server_manager :: proc "contextless" () -> Text_Server_Manager {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Text_Server_Manager_name)
    }

    return cast(Text_Server_Manager)__ptr
}
singleton_navigation_server2d_manager :: proc "contextless" () -> Navigation_Server2d_Manager {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Navigation_Server2d_Manager_name)
    }

    return cast(Navigation_Server2d_Manager)__ptr
}
singleton_physics_server2d_manager :: proc "contextless" () -> Physics_Server2d_Manager {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Physics_Server2d_Manager_name)
    }

    return cast(Physics_Server2d_Manager)__ptr
}
singleton_navigation_server3d_manager :: proc "contextless" () -> Navigation_Server3d_Manager {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Navigation_Server3d_Manager_name)
    }

    return cast(Navigation_Server3d_Manager)__ptr
}
singleton_physics_server3d_manager :: proc "contextless" () -> Physics_Server3d_Manager {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Physics_Server3d_Manager_name)
    }

    return cast(Physics_Server3d_Manager)__ptr
}
singleton_navigation_mesh_generator :: proc "contextless" () -> Navigation_Mesh_Generator {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Navigation_Mesh_Generator_name)
    }

    return cast(Navigation_Mesh_Generator)__ptr
}
singleton_ip :: proc "contextless" () -> Ip {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Ip_name)
    }

    return cast(Ip)__ptr
}
singleton_geometry2d :: proc "contextless" () -> Geometry2d {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Geometry2d_name)
    }

    return cast(Geometry2d)__ptr
}
singleton_geometry3d :: proc "contextless" () -> Geometry3d {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Geometry3d_name)
    }

    return cast(Geometry3d)__ptr
}
singleton_resource_loader :: proc "contextless" () -> Resource_Loader {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Resource_Loader_name)
    }

    return cast(Resource_Loader)__ptr
}
singleton_resource_saver :: proc "contextless" () -> Resource_Saver {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Resource_Saver_name)
    }

    return cast(Resource_Saver)__ptr
}
singleton_marshalls :: proc "contextless" () -> Marshalls {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Marshalls_name)
    }

    return cast(Marshalls)__ptr
}
singleton_translation_server :: proc "contextless" () -> Translation_Server {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Translation_Server_name)
    }

    return cast(Translation_Server)__ptr
}
singleton_input :: proc "contextless" () -> Input {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Input_name)
    }

    return cast(Input)__ptr
}
singleton_input_map :: proc "contextless" () -> Input_Map {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Input_Map_name)
    }

    return cast(Input_Map)__ptr
}
singleton_engine_debugger :: proc "contextless" () -> Engine_Debugger {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Engine_Debugger_name)
    }

    return cast(Engine_Debugger)__ptr
}
singleton_gd_extension_manager :: proc "contextless" () -> Gd_Extension_Manager {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Gd_Extension_Manager_name)
    }

    return cast(Gd_Extension_Manager)__ptr
}
singleton_resource_uid :: proc "contextless" () -> Resource_Uid {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Resource_Uid_name)
    }

    return cast(Resource_Uid)__ptr
}
singleton_worker_thread_pool :: proc "contextless" () -> Worker_Thread_Pool {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Worker_Thread_Pool_name)
    }

    return cast(Worker_Thread_Pool)__ptr
}
singleton_theme_db :: proc "contextless" () -> Theme_Db {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Theme_Db_name)
    }

    return cast(Theme_Db)__ptr
}
singleton_texture_streaming :: proc "contextless" () -> Texture_Streaming {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Texture_Streaming_name)
    }

    return cast(Texture_Streaming)__ptr
}
singleton_editor_interface :: proc "contextless" () -> Editor_Interface {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Editor_Interface_name)
    }

    return cast(Editor_Interface)__ptr
}
singleton_gd_script_language_protocol :: proc "contextless" () -> Gd_Script_Language_Protocol {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Gd_Script_Language_Protocol_name)
    }

    return cast(Gd_Script_Language_Protocol)__ptr
}
singleton_java_class_wrapper :: proc "contextless" () -> Java_Class_Wrapper {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Java_Class_Wrapper_name)
    }

    return cast(Java_Class_Wrapper)__ptr
}
singleton_java_script_bridge :: proc "contextless" () -> Java_Script_Bridge {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Java_Script_Bridge_name)
    }

    return cast(Java_Script_Bridge)__ptr
}
singleton_accessibility_server :: proc "contextless" () -> Accessibility_Server {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Accessibility_Server_name)
    }

    return cast(Accessibility_Server)__ptr
}
singleton_audio_server :: proc "contextless" () -> Audio_Server {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Audio_Server_name)
    }

    return cast(Audio_Server)__ptr
}
singleton_camera_server :: proc "contextless" () -> Camera_Server {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Camera_Server_name)
    }

    return cast(Camera_Server)__ptr
}
singleton_display_server :: proc "contextless" () -> Display_Server {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Display_Server_name)
    }

    return cast(Display_Server)__ptr
}
singleton_native_menu :: proc "contextless" () -> Native_Menu {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Native_Menu_name)
    }

    return cast(Native_Menu)__ptr
}
singleton_rendering_server :: proc "contextless" () -> Rendering_Server {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Rendering_Server_name)
    }

    return cast(Rendering_Server)__ptr
}
singleton_navigation_server2d :: proc "contextless" () -> Navigation_Server2d {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Navigation_Server2d_name)
    }

    return cast(Navigation_Server2d)__ptr
}
singleton_navigation_server3d :: proc "contextless" () -> Navigation_Server3d {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Navigation_Server3d_name)
    }

    return cast(Navigation_Server3d)__ptr
}
singleton_physics_server2d :: proc "contextless" () -> Physics_Server2d {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Physics_Server2d_name)
    }

    return cast(Physics_Server2d)__ptr
}
singleton_physics_server3d :: proc "contextless" () -> Physics_Server3d {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Physics_Server3d_name)
    }

    return cast(Physics_Server3d)__ptr
}
singleton_xr_server :: proc "contextless" () -> Xr_Server {
    @(static) __ptr: __bindgen_gde.ObjectPtr
    if __ptr == nil {
        __ptr = __bindgen_gde.global_get_singleton(&__Xr_Server_name)
    }

    return cast(Xr_Server)__ptr
}

// cast_class asks the engine whether `object` is a `C` (or a class derived from `C`) and
// returns it as a `C` handle: `(handle, true)` when it is, `(nil, false)` when it is not
// or `object` is nil. `C` must be a base or a derived class of `object`'s handle type;
// a cast between unrelated classes (`Label` to `Node2d`) does not compile.
//
//     if label, ok := gd.cast_class(node, gd.Label); ok { ... }
@(require_results)
cast_class :: proc "contextless" (
    object: $T,
    $C: typeid,
) -> (
    result: C,
    ok: bool,
) where intrinsics.type_is_pointer(T),
    intrinsics.type_is_pointer(C),
    intrinsics.type_is_subtype_of(intrinsics.type_elem_type(T), Object_Class),
    intrinsics.type_is_subtype_of(intrinsics.type_elem_type(C), Object_Class),
    (intrinsics.type_is_subtype_of(intrinsics.type_elem_type(C), intrinsics.type_elem_type(T)) ||
            intrinsics.type_is_subtype_of(intrinsics.type_elem_type(T), intrinsics.type_elem_type(C))) {
    if object == nil {
        return nil, false
    }
    class_tag := __bindgen_gde.classdb_get_class_tag(class_name_ref(C))
    result_ptr := __bindgen_gde.object_cast_to(object, class_tag)
    if result_ptr != nil {
        return (cast(C)result_ptr), true
    }
    return nil, false
}

// class_name_ref returns the engine class name of the class handle type `C`.
class_name_ref :: proc "contextless" ($C: typeid) -> ^String_Name {
    switch typeid_of(C) {
    case typeid_of(Object): return object_name_ref()
    case typeid_of(Ref_Counted): return ref_counted_name_ref()
    case typeid_of(Aes_Context): return aes_context_name_ref()
    case typeid_of(A_Star2d): return a_star2d_name_ref()
    case typeid_of(A_Star3d): return a_star3d_name_ref()
    case typeid_of(A_Star_Grid2d): return a_star_grid2d_name_ref()
    case typeid_of(Accept_Dialog): return accept_dialog_name_ref()
    case typeid_of(Accessibility_Server): return accessibility_server_name_ref()
    case typeid_of(Aim_Modifier3d): return aim_modifier3d_name_ref()
    case typeid_of(Animatable_Body2d): return animatable_body2d_name_ref()
    case typeid_of(Animatable_Body3d): return animatable_body3d_name_ref()
    case typeid_of(Animated_Sprite2d): return animated_sprite2d_name_ref()
    case typeid_of(Animated_Sprite3d): return animated_sprite3d_name_ref()
    case typeid_of(Animated_Texture): return animated_texture_name_ref()
    case typeid_of(Animation): return animation_name_ref()
    case typeid_of(Animation_Library): return animation_library_name_ref()
    case typeid_of(Animation_Mixer): return animation_mixer_name_ref()
    case typeid_of(Animation_Node): return animation_node_name_ref()
    case typeid_of(Animation_Node_Add2): return animation_node_add2_name_ref()
    case typeid_of(Animation_Node_Add3): return animation_node_add3_name_ref()
    case typeid_of(Animation_Node_Animation): return animation_node_animation_name_ref()
    case typeid_of(Animation_Node_Blend2): return animation_node_blend2_name_ref()
    case typeid_of(Animation_Node_Blend3): return animation_node_blend3_name_ref()
    case typeid_of(Animation_Node_Blend_Space1d): return animation_node_blend_space1d_name_ref()
    case typeid_of(Animation_Node_Blend_Space2d): return animation_node_blend_space2d_name_ref()
    case typeid_of(Animation_Node_Blend_Tree): return animation_node_blend_tree_name_ref()
    case typeid_of(Animation_Node_Extension): return animation_node_extension_name_ref()
    case typeid_of(Animation_Node_Observer): return animation_node_observer_name_ref()
    case typeid_of(Animation_Node_Observer_Blend_Space): return animation_node_observer_blend_space_name_ref()
    case typeid_of(Animation_Node_Observer_One_Shot): return animation_node_observer_one_shot_name_ref()
    case typeid_of(Animation_Node_Observer_Transition): return animation_node_observer_transition_name_ref()
    case typeid_of(Animation_Node_One_Shot): return animation_node_one_shot_name_ref()
    case typeid_of(Animation_Node_Output): return animation_node_output_name_ref()
    case typeid_of(Animation_Node_State_Machine): return animation_node_state_machine_name_ref()
    case typeid_of(Animation_Node_State_Machine_Playback): return animation_node_state_machine_playback_name_ref()
    case typeid_of(Animation_Node_State_Machine_Transition): return animation_node_state_machine_transition_name_ref()
    case typeid_of(Animation_Node_Sub2): return animation_node_sub2_name_ref()
    case typeid_of(Animation_Node_Sync): return animation_node_sync_name_ref()
    case typeid_of(Animation_Node_Time_Scale): return animation_node_time_scale_name_ref()
    case typeid_of(Animation_Node_Time_Seek): return animation_node_time_seek_name_ref()
    case typeid_of(Animation_Node_Transition): return animation_node_transition_name_ref()
    case typeid_of(Animation_Player): return animation_player_name_ref()
    case typeid_of(Animation_Root_Node): return animation_root_node_name_ref()
    case typeid_of(Animation_Tree): return animation_tree_name_ref()
    case typeid_of(Area2d): return area2d_name_ref()
    case typeid_of(Area3d): return area3d_name_ref()
    case typeid_of(Area_Light3d): return area_light3d_name_ref()
    case typeid_of(Array_Mesh): return array_mesh_name_ref()
    case typeid_of(Array_Occluder3d): return array_occluder3d_name_ref()
    case typeid_of(Aspect_Ratio_Container): return aspect_ratio_container_name_ref()
    case typeid_of(Atlas_Texture): return atlas_texture_name_ref()
    case typeid_of(Audio_Bus_Layout): return audio_bus_layout_name_ref()
    case typeid_of(Audio_Effect): return audio_effect_name_ref()
    case typeid_of(Audio_Effect_Amplify): return audio_effect_amplify_name_ref()
    case typeid_of(Audio_Effect_Band_Limit_Filter): return audio_effect_band_limit_filter_name_ref()
    case typeid_of(Audio_Effect_Band_Pass_Filter): return audio_effect_band_pass_filter_name_ref()
    case typeid_of(Audio_Effect_Capture): return audio_effect_capture_name_ref()
    case typeid_of(Audio_Effect_Chorus): return audio_effect_chorus_name_ref()
    case typeid_of(Audio_Effect_Compressor): return audio_effect_compressor_name_ref()
    case typeid_of(Audio_Effect_Delay): return audio_effect_delay_name_ref()
    case typeid_of(Audio_Effect_Distortion): return audio_effect_distortion_name_ref()
    case typeid_of(Audio_Effect_Eq): return audio_effect_eq_name_ref()
    case typeid_of(Audio_Effect_Eq10): return audio_effect_eq10_name_ref()
    case typeid_of(Audio_Effect_Eq21): return audio_effect_eq21_name_ref()
    case typeid_of(Audio_Effect_Eq6): return audio_effect_eq6_name_ref()
    case typeid_of(Audio_Effect_Filter): return audio_effect_filter_name_ref()
    case typeid_of(Audio_Effect_Hard_Limiter): return audio_effect_hard_limiter_name_ref()
    case typeid_of(Audio_Effect_High_Pass_Filter): return audio_effect_high_pass_filter_name_ref()
    case typeid_of(Audio_Effect_High_Shelf_Filter): return audio_effect_high_shelf_filter_name_ref()
    case typeid_of(Audio_Effect_Instance): return audio_effect_instance_name_ref()
    case typeid_of(Audio_Effect_Limiter): return audio_effect_limiter_name_ref()
    case typeid_of(Audio_Effect_Low_Pass_Filter): return audio_effect_low_pass_filter_name_ref()
    case typeid_of(Audio_Effect_Low_Shelf_Filter): return audio_effect_low_shelf_filter_name_ref()
    case typeid_of(Audio_Effect_Notch_Filter): return audio_effect_notch_filter_name_ref()
    case typeid_of(Audio_Effect_Panner): return audio_effect_panner_name_ref()
    case typeid_of(Audio_Effect_Phaser): return audio_effect_phaser_name_ref()
    case typeid_of(Audio_Effect_Pitch_Shift): return audio_effect_pitch_shift_name_ref()
    case typeid_of(Audio_Effect_Record): return audio_effect_record_name_ref()
    case typeid_of(Audio_Effect_Reverb): return audio_effect_reverb_name_ref()
    case typeid_of(Audio_Effect_Spectrum_Analyzer): return audio_effect_spectrum_analyzer_name_ref()
    case typeid_of(Audio_Effect_Spectrum_Analyzer_Instance): return audio_effect_spectrum_analyzer_instance_name_ref()
    case typeid_of(Audio_Effect_Stereo_Enhance): return audio_effect_stereo_enhance_name_ref()
    case typeid_of(Audio_Listener2d): return audio_listener2d_name_ref()
    case typeid_of(Audio_Listener3d): return audio_listener3d_name_ref()
    case typeid_of(Audio_Sample): return audio_sample_name_ref()
    case typeid_of(Audio_Sample_Playback): return audio_sample_playback_name_ref()
    case typeid_of(Audio_Server): return audio_server_name_ref()
    case typeid_of(Audio_Stream): return audio_stream_name_ref()
    case typeid_of(Audio_Stream_Generator): return audio_stream_generator_name_ref()
    case typeid_of(Audio_Stream_Generator_Playback): return audio_stream_generator_playback_name_ref()
    case typeid_of(Audio_Stream_Interactive): return audio_stream_interactive_name_ref()
    case typeid_of(Audio_Stream_Mp3): return audio_stream_mp3_name_ref()
    case typeid_of(Audio_Stream_Microphone): return audio_stream_microphone_name_ref()
    case typeid_of(Audio_Stream_Ogg_Vorbis): return audio_stream_ogg_vorbis_name_ref()
    case typeid_of(Audio_Stream_Playback): return audio_stream_playback_name_ref()
    case typeid_of(Audio_Stream_Playback_Interactive): return audio_stream_playback_interactive_name_ref()
    case typeid_of(Audio_Stream_Playback_Ogg_Vorbis): return audio_stream_playback_ogg_vorbis_name_ref()
    case typeid_of(Audio_Stream_Playback_Playlist): return audio_stream_playback_playlist_name_ref()
    case typeid_of(Audio_Stream_Playback_Polyphonic): return audio_stream_playback_polyphonic_name_ref()
    case typeid_of(Audio_Stream_Playback_Resampled): return audio_stream_playback_resampled_name_ref()
    case typeid_of(Audio_Stream_Playback_Synchronized): return audio_stream_playback_synchronized_name_ref()
    case typeid_of(Audio_Stream_Player): return audio_stream_player_name_ref()
    case typeid_of(Audio_Stream_Player2d): return audio_stream_player2d_name_ref()
    case typeid_of(Audio_Stream_Player3d): return audio_stream_player3d_name_ref()
    case typeid_of(Audio_Stream_Playlist): return audio_stream_playlist_name_ref()
    case typeid_of(Audio_Stream_Polyphonic): return audio_stream_polyphonic_name_ref()
    case typeid_of(Audio_Stream_Randomizer): return audio_stream_randomizer_name_ref()
    case typeid_of(Audio_Stream_Synchronized): return audio_stream_synchronized_name_ref()
    case typeid_of(Audio_Stream_Wav): return audio_stream_wav_name_ref()
    case typeid_of(Await_Tweener): return await_tweener_name_ref()
    case typeid_of(Back_Buffer_Copy): return back_buffer_copy_name_ref()
    case typeid_of(Base_Button): return base_button_name_ref()
    case typeid_of(Base_Material3d): return base_material3d_name_ref()
    case typeid_of(Bit_Map): return bit_map_name_ref()
    case typeid_of(Blit_Material): return blit_material_name_ref()
    case typeid_of(Bone2d): return bone2d_name_ref()
    case typeid_of(Bone_Attachment3d): return bone_attachment3d_name_ref()
    case typeid_of(Bone_Constraint3d): return bone_constraint3d_name_ref()
    case typeid_of(Bone_Map): return bone_map_name_ref()
    case typeid_of(Bone_Space_Adjuster3d): return bone_space_adjuster3d_name_ref()
    case typeid_of(Bone_Twist_Disperser3d): return bone_twist_disperser3d_name_ref()
    case typeid_of(Box_Container): return box_container_name_ref()
    case typeid_of(Box_Mesh): return box_mesh_name_ref()
    case typeid_of(Box_Occluder3d): return box_occluder3d_name_ref()
    case typeid_of(Box_Shape3d): return box_shape3d_name_ref()
    case typeid_of(Button): return button_name_ref()
    case typeid_of(Button_Group): return button_group_name_ref()
    case typeid_of(Ccdik3d): return ccdik3d_name_ref()
    case typeid_of(Cpu_Particles2d): return cpu_particles2d_name_ref()
    case typeid_of(Cpu_Particles3d): return cpu_particles3d_name_ref()
    case typeid_of(Csg_Box3d): return csg_box3d_name_ref()
    case typeid_of(Csg_Combiner3d): return csg_combiner3d_name_ref()
    case typeid_of(Csg_Cylinder3d): return csg_cylinder3d_name_ref()
    case typeid_of(Csg_Mesh3d): return csg_mesh3d_name_ref()
    case typeid_of(Csg_Polygon3d): return csg_polygon3d_name_ref()
    case typeid_of(Csg_Primitive3d): return csg_primitive3d_name_ref()
    case typeid_of(Csg_Shape3d): return csg_shape3d_name_ref()
    case typeid_of(Csg_Sphere3d): return csg_sphere3d_name_ref()
    case typeid_of(Csg_Torus3d): return csg_torus3d_name_ref()
    case typeid_of(Callback_Tweener): return callback_tweener_name_ref()
    case typeid_of(Camera2d): return camera2d_name_ref()
    case typeid_of(Camera3d): return camera3d_name_ref()
    case typeid_of(Camera_Attributes): return camera_attributes_name_ref()
    case typeid_of(Camera_Attributes_Physical): return camera_attributes_physical_name_ref()
    case typeid_of(Camera_Attributes_Practical): return camera_attributes_practical_name_ref()
    case typeid_of(Camera_Feed): return camera_feed_name_ref()
    case typeid_of(Camera_Server): return camera_server_name_ref()
    case typeid_of(Camera_Texture): return camera_texture_name_ref()
    case typeid_of(Canvas_Group): return canvas_group_name_ref()
    case typeid_of(Canvas_Item): return canvas_item_name_ref()
    case typeid_of(Canvas_Item_Material): return canvas_item_material_name_ref()
    case typeid_of(Canvas_Layer): return canvas_layer_name_ref()
    case typeid_of(Canvas_Modulate): return canvas_modulate_name_ref()
    case typeid_of(Canvas_Texture): return canvas_texture_name_ref()
    case typeid_of(Capsule_Mesh): return capsule_mesh_name_ref()
    case typeid_of(Capsule_Shape2d): return capsule_shape2d_name_ref()
    case typeid_of(Capsule_Shape3d): return capsule_shape3d_name_ref()
    case typeid_of(Center_Container): return center_container_name_ref()
    case typeid_of(Chain_Ik3d): return chain_ik3d_name_ref()
    case typeid_of(Char_Fx_Transform): return char_fx_transform_name_ref()
    case typeid_of(Character_Body2d): return character_body2d_name_ref()
    case typeid_of(Character_Body3d): return character_body3d_name_ref()
    case typeid_of(Check_Box): return check_box_name_ref()
    case typeid_of(Check_Button): return check_button_name_ref()
    case typeid_of(Circle_Shape2d): return circle_shape2d_name_ref()
    case typeid_of(Class_Db): return class_db_name_ref()
    case typeid_of(Code_Edit): return code_edit_name_ref()
    case typeid_of(Code_Highlighter): return code_highlighter_name_ref()
    case typeid_of(Collision_Object2d): return collision_object2d_name_ref()
    case typeid_of(Collision_Object3d): return collision_object3d_name_ref()
    case typeid_of(Collision_Polygon2d): return collision_polygon2d_name_ref()
    case typeid_of(Collision_Polygon3d): return collision_polygon3d_name_ref()
    case typeid_of(Collision_Shape2d): return collision_shape2d_name_ref()
    case typeid_of(Collision_Shape3d): return collision_shape3d_name_ref()
    case typeid_of(Color_Palette): return color_palette_name_ref()
    case typeid_of(Color_Picker): return color_picker_name_ref()
    case typeid_of(Color_Picker_Button): return color_picker_button_name_ref()
    case typeid_of(Color_Rect): return color_rect_name_ref()
    case typeid_of(Compositor): return compositor_name_ref()
    case typeid_of(Compositor_Effect): return compositor_effect_name_ref()
    case typeid_of(Compressed_Cubemap): return compressed_cubemap_name_ref()
    case typeid_of(Compressed_Cubemap_Array): return compressed_cubemap_array_name_ref()
    case typeid_of(Compressed_Texture2d): return compressed_texture2d_name_ref()
    case typeid_of(Compressed_Texture2d_Array): return compressed_texture2d_array_name_ref()
    case typeid_of(Compressed_Texture3d): return compressed_texture3d_name_ref()
    case typeid_of(Compressed_Texture_Layered): return compressed_texture_layered_name_ref()
    case typeid_of(Concave_Polygon_Shape2d): return concave_polygon_shape2d_name_ref()
    case typeid_of(Concave_Polygon_Shape3d): return concave_polygon_shape3d_name_ref()
    case typeid_of(Cone_Twist_Joint3d): return cone_twist_joint3d_name_ref()
    case typeid_of(Config_File): return config_file_name_ref()
    case typeid_of(Confirmation_Dialog): return confirmation_dialog_name_ref()
    case typeid_of(Container): return container_name_ref()
    case typeid_of(Control): return control_name_ref()
    case typeid_of(Convert_Transform_Modifier3d): return convert_transform_modifier3d_name_ref()
    case typeid_of(Convex_Polygon_Shape2d): return convex_polygon_shape2d_name_ref()
    case typeid_of(Convex_Polygon_Shape3d): return convex_polygon_shape3d_name_ref()
    case typeid_of(Copy_Transform_Modifier3d): return copy_transform_modifier3d_name_ref()
    case typeid_of(Crypto): return crypto_name_ref()
    case typeid_of(Crypto_Key): return crypto_key_name_ref()
    case typeid_of(Cubemap): return cubemap_name_ref()
    case typeid_of(Cubemap_Array): return cubemap_array_name_ref()
    case typeid_of(Curve): return curve_name_ref()
    case typeid_of(Curve2d): return curve2d_name_ref()
    case typeid_of(Curve3d): return curve3d_name_ref()
    case typeid_of(Curve_Texture): return curve_texture_name_ref()
    case typeid_of(Curve_Xyz_Texture): return curve_xyz_texture_name_ref()
    case typeid_of(Cylinder_Mesh): return cylinder_mesh_name_ref()
    case typeid_of(Cylinder_Shape3d): return cylinder_shape3d_name_ref()
    case typeid_of(Dpi_Texture): return dpi_texture_name_ref()
    case typeid_of(Dtls_Server): return dtls_server_name_ref()
    case typeid_of(Damped_Spring_Joint2d): return damped_spring_joint2d_name_ref()
    case typeid_of(Decal): return decal_name_ref()
    case typeid_of(Dir_Access): return dir_access_name_ref()
    case typeid_of(Directional_Light2d): return directional_light2d_name_ref()
    case typeid_of(Directional_Light3d): return directional_light3d_name_ref()
    case typeid_of(Display_Server): return display_server_name_ref()
    case typeid_of(Drawable_Texture2d): return drawable_texture2d_name_ref()
    case typeid_of(E_Net_Connection): return e_net_connection_name_ref()
    case typeid_of(E_Net_Multiplayer_Peer): return e_net_multiplayer_peer_name_ref()
    case typeid_of(E_Net_Packet_Peer): return e_net_packet_peer_name_ref()
    case typeid_of(Editor_Command_Palette): return editor_command_palette_name_ref()
    case typeid_of(Editor_Context_Menu_Plugin): return editor_context_menu_plugin_name_ref()
    case typeid_of(Editor_Debugger_Plugin): return editor_debugger_plugin_name_ref()
    case typeid_of(Editor_Debugger_Session): return editor_debugger_session_name_ref()
    case typeid_of(Editor_Dock): return editor_dock_name_ref()
    case typeid_of(Editor_Export_Platform): return editor_export_platform_name_ref()
    case typeid_of(Editor_Export_Platform_Android): return editor_export_platform_android_name_ref()
    case typeid_of(Editor_Export_Platform_Apple_Embedded): return editor_export_platform_apple_embedded_name_ref()
    case typeid_of(Editor_Export_Platform_Extension): return editor_export_platform_extension_name_ref()
    case typeid_of(Editor_Export_Platform_Ios): return editor_export_platform_ios_name_ref()
    case typeid_of(Editor_Export_Platform_Linux_Bsd): return editor_export_platform_linux_bsd_name_ref()
    case typeid_of(Editor_Export_Platform_Mac_Os): return editor_export_platform_mac_os_name_ref()
    case typeid_of(Editor_Export_Platform_Pc): return editor_export_platform_pc_name_ref()
    case typeid_of(Editor_Export_Platform_Vision_Os): return editor_export_platform_vision_os_name_ref()
    case typeid_of(Editor_Export_Platform_Web): return editor_export_platform_web_name_ref()
    case typeid_of(Editor_Export_Platform_Windows): return editor_export_platform_windows_name_ref()
    case typeid_of(Editor_Export_Plugin): return editor_export_plugin_name_ref()
    case typeid_of(Editor_Export_Preset): return editor_export_preset_name_ref()
    case typeid_of(Editor_Feature_Profile): return editor_feature_profile_name_ref()
    case typeid_of(Editor_File_Dialog): return editor_file_dialog_name_ref()
    case typeid_of(Editor_File_System): return editor_file_system_name_ref()
    case typeid_of(Editor_File_System_Directory): return editor_file_system_directory_name_ref()
    case typeid_of(Editor_File_System_Import_Format_Support_Query): return editor_file_system_import_format_support_query_name_ref()
    case typeid_of(Editor_Import_Plugin): return editor_import_plugin_name_ref()
    case typeid_of(Editor_Inspector): return editor_inspector_name_ref()
    case typeid_of(Editor_Inspector_Plugin): return editor_inspector_plugin_name_ref()
    case typeid_of(Editor_Interface): return editor_interface_name_ref()
    case typeid_of(Editor_Node3d_Gizmo): return editor_node3d_gizmo_name_ref()
    case typeid_of(Editor_Node3d_Gizmo_Plugin): return editor_node3d_gizmo_plugin_name_ref()
    case typeid_of(Editor_Paths): return editor_paths_name_ref()
    case typeid_of(Editor_Plugin): return editor_plugin_name_ref()
    case typeid_of(Editor_Property): return editor_property_name_ref()
    case typeid_of(Editor_Resource_Conversion_Plugin): return editor_resource_conversion_plugin_name_ref()
    case typeid_of(Editor_Resource_Picker): return editor_resource_picker_name_ref()
    case typeid_of(Editor_Resource_Preview): return editor_resource_preview_name_ref()
    case typeid_of(Editor_Resource_Preview_Generator): return editor_resource_preview_generator_name_ref()
    case typeid_of(Editor_Resource_Tooltip_Plugin): return editor_resource_tooltip_plugin_name_ref()
    case typeid_of(Editor_Scene_Format_Importer): return editor_scene_format_importer_name_ref()
    case typeid_of(Editor_Scene_Format_Importer_Blend): return editor_scene_format_importer_blend_name_ref()
    case typeid_of(Editor_Scene_Format_Importer_Fbx2gltf): return editor_scene_format_importer_fbx2gltf_name_ref()
    case typeid_of(Editor_Scene_Format_Importer_Gltf): return editor_scene_format_importer_gltf_name_ref()
    case typeid_of(Editor_Scene_Format_Importer_Ufbx): return editor_scene_format_importer_ufbx_name_ref()
    case typeid_of(Editor_Scene_Post_Import): return editor_scene_post_import_name_ref()
    case typeid_of(Editor_Scene_Post_Import_Plugin): return editor_scene_post_import_plugin_name_ref()
    case typeid_of(Editor_Script): return editor_script_name_ref()
    case typeid_of(Editor_Script_Picker): return editor_script_picker_name_ref()
    case typeid_of(Editor_Selection): return editor_selection_name_ref()
    case typeid_of(Editor_Settings): return editor_settings_name_ref()
    case typeid_of(Editor_Spin_Slider): return editor_spin_slider_name_ref()
    case typeid_of(Editor_Syntax_Highlighter): return editor_syntax_highlighter_name_ref()
    case typeid_of(Editor_Toaster): return editor_toaster_name_ref()
    case typeid_of(Editor_Translation_Parser_Plugin): return editor_translation_parser_plugin_name_ref()
    case typeid_of(Editor_Undo_Redo_Manager): return editor_undo_redo_manager_name_ref()
    case typeid_of(Editor_Vcs_Interface): return editor_vcs_interface_name_ref()
    case typeid_of(Encoded_Object_As_Id): return encoded_object_as_id_name_ref()
    case typeid_of(Engine): return engine_name_ref()
    case typeid_of(Engine_Debugger): return engine_debugger_name_ref()
    case typeid_of(Engine_Profiler): return engine_profiler_name_ref()
    case typeid_of(Environment): return environment_name_ref()
    case typeid_of(Expression): return expression_name_ref()
    case typeid_of(External_Texture): return external_texture_name_ref()
    case typeid_of(Fabrik3d): return fabrik3d_name_ref()
    case typeid_of(Fbx_Document): return fbx_document_name_ref()
    case typeid_of(Fbx_State): return fbx_state_name_ref()
    case typeid_of(Fast_Noise_Lite): return fast_noise_lite_name_ref()
    case typeid_of(File_Access): return file_access_name_ref()
    case typeid_of(File_Dialog): return file_dialog_name_ref()
    case typeid_of(File_System_Dock): return file_system_dock_name_ref()
    case typeid_of(Flow_Container): return flow_container_name_ref()
    case typeid_of(Fog_Material): return fog_material_name_ref()
    case typeid_of(Fog_Volume): return fog_volume_name_ref()
    case typeid_of(Foldable_Container): return foldable_container_name_ref()
    case typeid_of(Foldable_Group): return foldable_group_name_ref()
    case typeid_of(Font): return font_name_ref()
    case typeid_of(Font_File): return font_file_name_ref()
    case typeid_of(Font_Variation): return font_variation_name_ref()
    case typeid_of(Framebuffer_Cache_Rd): return framebuffer_cache_rd_name_ref()
    case typeid_of(Fuzzy_Search): return fuzzy_search_name_ref()
    case typeid_of(Fuzzy_Search_Match): return fuzzy_search_match_name_ref()
    case typeid_of(Gd_Extension): return gd_extension_name_ref()
    case typeid_of(Gd_Extension_Manager): return gd_extension_manager_name_ref()
    case typeid_of(Gd_Script): return gd_script_name_ref()
    case typeid_of(Gd_Script_Language_Protocol): return gd_script_language_protocol_name_ref()
    case typeid_of(Gd_Script_Syntax_Highlighter): return gd_script_syntax_highlighter_name_ref()
    case typeid_of(Gd_Script_Text_Document): return gd_script_text_document_name_ref()
    case typeid_of(Gd_Script_Workspace): return gd_script_workspace_name_ref()
    case typeid_of(Gltf_Accessor): return gltf_accessor_name_ref()
    case typeid_of(Gltf_Animation): return gltf_animation_name_ref()
    case typeid_of(Gltf_Buffer_View): return gltf_buffer_view_name_ref()
    case typeid_of(Gltf_Camera): return gltf_camera_name_ref()
    case typeid_of(Gltf_Document): return gltf_document_name_ref()
    case typeid_of(Gltf_Document_Extension): return gltf_document_extension_name_ref()
    case typeid_of(Gltf_Document_Extension_Convert_Importer_Mesh): return gltf_document_extension_convert_importer_mesh_name_ref()
    case typeid_of(Gltf_Light): return gltf_light_name_ref()
    case typeid_of(Gltf_Mesh): return gltf_mesh_name_ref()
    case typeid_of(Gltf_Node): return gltf_node_name_ref()
    case typeid_of(Gltf_Object_Model_Property): return gltf_object_model_property_name_ref()
    case typeid_of(Gltf_Physics_Body): return gltf_physics_body_name_ref()
    case typeid_of(Gltf_Physics_Shape): return gltf_physics_shape_name_ref()
    case typeid_of(Gltf_Skeleton): return gltf_skeleton_name_ref()
    case typeid_of(Gltf_Skin): return gltf_skin_name_ref()
    case typeid_of(Gltf_Spec_Gloss): return gltf_spec_gloss_name_ref()
    case typeid_of(Gltf_State): return gltf_state_name_ref()
    case typeid_of(Gltf_Texture): return gltf_texture_name_ref()
    case typeid_of(Gltf_Texture_Sampler): return gltf_texture_sampler_name_ref()
    case typeid_of(Gpu_Particles2d): return gpu_particles2d_name_ref()
    case typeid_of(Gpu_Particles3d): return gpu_particles3d_name_ref()
    case typeid_of(Gpu_Particles_Attractor3d): return gpu_particles_attractor3d_name_ref()
    case typeid_of(Gpu_Particles_Attractor_Box3d): return gpu_particles_attractor_box3d_name_ref()
    case typeid_of(Gpu_Particles_Attractor_Sphere3d): return gpu_particles_attractor_sphere3d_name_ref()
    case typeid_of(Gpu_Particles_Attractor_Vector_Field3d): return gpu_particles_attractor_vector_field3d_name_ref()
    case typeid_of(Gpu_Particles_Collision3d): return gpu_particles_collision3d_name_ref()
    case typeid_of(Gpu_Particles_Collision_Box3d): return gpu_particles_collision_box3d_name_ref()
    case typeid_of(Gpu_Particles_Collision_Height_Field3d): return gpu_particles_collision_height_field3d_name_ref()
    case typeid_of(Gpu_Particles_Collision_Sdf3d): return gpu_particles_collision_sdf3d_name_ref()
    case typeid_of(Gpu_Particles_Collision_Sphere3d): return gpu_particles_collision_sphere3d_name_ref()
    case typeid_of(Generic6dof_Joint3d): return generic6dof_joint3d_name_ref()
    case typeid_of(Geometry2d): return geometry2d_name_ref()
    case typeid_of(Geometry3d): return geometry3d_name_ref()
    case typeid_of(Geometry_Instance3d): return geometry_instance3d_name_ref()
    case typeid_of(Godot_Instance): return godot_instance_name_ref()
    case typeid_of(Gradient): return gradient_name_ref()
    case typeid_of(Gradient_Texture1d): return gradient_texture1d_name_ref()
    case typeid_of(Gradient_Texture2d): return gradient_texture2d_name_ref()
    case typeid_of(Graph_Edit): return graph_edit_name_ref()
    case typeid_of(Graph_Element): return graph_element_name_ref()
    case typeid_of(Graph_Frame): return graph_frame_name_ref()
    case typeid_of(Graph_Node): return graph_node_name_ref()
    case typeid_of(Grid_Container): return grid_container_name_ref()
    case typeid_of(Grid_Map): return grid_map_name_ref()
    case typeid_of(Grid_Map_Editor_Plugin): return grid_map_editor_plugin_name_ref()
    case typeid_of(Groove_Joint2d): return groove_joint2d_name_ref()
    case typeid_of(H_Box_Container): return h_box_container_name_ref()
    case typeid_of(H_Flow_Container): return h_flow_container_name_ref()
    case typeid_of(Hmac_Context): return hmac_context_name_ref()
    case typeid_of(H_Scroll_Bar): return h_scroll_bar_name_ref()
    case typeid_of(H_Separator): return h_separator_name_ref()
    case typeid_of(H_Slider): return h_slider_name_ref()
    case typeid_of(H_Split_Container): return h_split_container_name_ref()
    case typeid_of(Http_Client): return http_client_name_ref()
    case typeid_of(Http_Request): return http_request_name_ref()
    case typeid_of(Hashing_Context): return hashing_context_name_ref()
    case typeid_of(Height_Map_Shape3d): return height_map_shape3d_name_ref()
    case typeid_of(Hinge_Joint3d): return hinge_joint3d_name_ref()
    case typeid_of(Ik_Modifier3d): return ik_modifier3d_name_ref()
    case typeid_of(Ip): return ip_name_ref()
    case typeid_of(Image): return image_name_ref()
    case typeid_of(Image_Format_Loader): return image_format_loader_name_ref()
    case typeid_of(Image_Format_Loader_Extension): return image_format_loader_extension_name_ref()
    case typeid_of(Image_Texture): return image_texture_name_ref()
    case typeid_of(Image_Texture3d): return image_texture3d_name_ref()
    case typeid_of(Image_Texture_Layered): return image_texture_layered_name_ref()
    case typeid_of(Immediate_Mesh): return immediate_mesh_name_ref()
    case typeid_of(Importer_Mesh): return importer_mesh_name_ref()
    case typeid_of(Importer_Mesh_Instance3d): return importer_mesh_instance3d_name_ref()
    case typeid_of(Input): return input_name_ref()
    case typeid_of(Input_Event): return input_event_name_ref()
    case typeid_of(Input_Event_Action): return input_event_action_name_ref()
    case typeid_of(Input_Event_From_Window): return input_event_from_window_name_ref()
    case typeid_of(Input_Event_Gesture): return input_event_gesture_name_ref()
    case typeid_of(Input_Event_Joypad_Button): return input_event_joypad_button_name_ref()
    case typeid_of(Input_Event_Joypad_Motion): return input_event_joypad_motion_name_ref()
    case typeid_of(Input_Event_Key): return input_event_key_name_ref()
    case typeid_of(Input_Event_Midi): return input_event_midi_name_ref()
    case typeid_of(Input_Event_Magnify_Gesture): return input_event_magnify_gesture_name_ref()
    case typeid_of(Input_Event_Mouse): return input_event_mouse_name_ref()
    case typeid_of(Input_Event_Mouse_Button): return input_event_mouse_button_name_ref()
    case typeid_of(Input_Event_Mouse_Motion): return input_event_mouse_motion_name_ref()
    case typeid_of(Input_Event_Pan_Gesture): return input_event_pan_gesture_name_ref()
    case typeid_of(Input_Event_Screen_Drag): return input_event_screen_drag_name_ref()
    case typeid_of(Input_Event_Screen_Touch): return input_event_screen_touch_name_ref()
    case typeid_of(Input_Event_Shortcut): return input_event_shortcut_name_ref()
    case typeid_of(Input_Event_With_Modifiers): return input_event_with_modifiers_name_ref()
    case typeid_of(Input_Map): return input_map_name_ref()
    case typeid_of(Instance_Placeholder): return instance_placeholder_name_ref()
    case typeid_of(Interval_Tweener): return interval_tweener_name_ref()
    case typeid_of(Item_List): return item_list_name_ref()
    case typeid_of(Iterate_Ik3d): return iterate_ik3d_name_ref()
    case typeid_of(Jni_Singleton): return jni_singleton_name_ref()
    case typeid_of(Json): return json_name_ref()
    case typeid_of(Jsonrpc): return jsonrpc_name_ref()
    case typeid_of(Jacobian_Ik3d): return jacobian_ik3d_name_ref()
    case typeid_of(Java_Class): return java_class_name_ref()
    case typeid_of(Java_Class_Wrapper): return java_class_wrapper_name_ref()
    case typeid_of(Java_Object): return java_object_name_ref()
    case typeid_of(Java_Script_Bridge): return java_script_bridge_name_ref()
    case typeid_of(Java_Script_Object): return java_script_object_name_ref()
    case typeid_of(Joint2d): return joint2d_name_ref()
    case typeid_of(Joint3d): return joint3d_name_ref()
    case typeid_of(Joint_Limitation3d): return joint_limitation3d_name_ref()
    case typeid_of(Joint_Limitation_Cone3d): return joint_limitation_cone3d_name_ref()
    case typeid_of(Kinematic_Collision2d): return kinematic_collision2d_name_ref()
    case typeid_of(Kinematic_Collision3d): return kinematic_collision3d_name_ref()
    case typeid_of(Label): return label_name_ref()
    case typeid_of(Label3d): return label3d_name_ref()
    case typeid_of(Label_Settings): return label_settings_name_ref()
    case typeid_of(Light2d): return light2d_name_ref()
    case typeid_of(Light3d): return light3d_name_ref()
    case typeid_of(Light_Occluder2d): return light_occluder2d_name_ref()
    case typeid_of(Lightmap_Gi): return lightmap_gi_name_ref()
    case typeid_of(Lightmap_Gi_Data): return lightmap_gi_data_name_ref()
    case typeid_of(Lightmap_Probe): return lightmap_probe_name_ref()
    case typeid_of(Lightmapper): return lightmapper_name_ref()
    case typeid_of(Lightmapper_Rd): return lightmapper_rd_name_ref()
    case typeid_of(Limit_Angular_Velocity_Modifier3d): return limit_angular_velocity_modifier3d_name_ref()
    case typeid_of(Line2d): return line2d_name_ref()
    case typeid_of(Line_Base3d): return line_base3d_name_ref()
    case typeid_of(Line_Edit): return line_edit_name_ref()
    case typeid_of(Link_Button): return link_button_name_ref()
    case typeid_of(Logger): return logger_name_ref()
    case typeid_of(Look_At_Modifier3d): return look_at_modifier3d_name_ref()
    case typeid_of(Main_Loop): return main_loop_name_ref()
    case typeid_of(Margin_Container): return margin_container_name_ref()
    case typeid_of(Marker2d): return marker2d_name_ref()
    case typeid_of(Marker3d): return marker3d_name_ref()
    case typeid_of(Marshalls): return marshalls_name_ref()
    case typeid_of(Material): return material_name_ref()
    case typeid_of(Menu_Bar): return menu_bar_name_ref()
    case typeid_of(Menu_Button): return menu_button_name_ref()
    case typeid_of(Mesh): return mesh_name_ref()
    case typeid_of(Mesh_Convex_Decomposition_Settings): return mesh_convex_decomposition_settings_name_ref()
    case typeid_of(Mesh_Data_Tool): return mesh_data_tool_name_ref()
    case typeid_of(Mesh_Instance2d): return mesh_instance2d_name_ref()
    case typeid_of(Mesh_Instance3d): return mesh_instance3d_name_ref()
    case typeid_of(Mesh_Library): return mesh_library_name_ref()
    case typeid_of(Mesh_Texture): return mesh_texture_name_ref()
    case typeid_of(Method_Tweener): return method_tweener_name_ref()
    case typeid_of(Missing_Node): return missing_node_name_ref()
    case typeid_of(Missing_Resource): return missing_resource_name_ref()
    case typeid_of(Mobile_Vr_Interface): return mobile_vr_interface_name_ref()
    case typeid_of(Modifier_Bone_Target3d): return modifier_bone_target3d_name_ref()
    case typeid_of(Movie_Writer): return movie_writer_name_ref()
    case typeid_of(Multi_Mesh): return multi_mesh_name_ref()
    case typeid_of(Multi_Mesh_Instance2d): return multi_mesh_instance2d_name_ref()
    case typeid_of(Multi_Mesh_Instance3d): return multi_mesh_instance3d_name_ref()
    case typeid_of(Multiplayer_Api): return multiplayer_api_name_ref()
    case typeid_of(Multiplayer_Api_Extension): return multiplayer_api_extension_name_ref()
    case typeid_of(Multiplayer_Peer): return multiplayer_peer_name_ref()
    case typeid_of(Multiplayer_Peer_Extension): return multiplayer_peer_extension_name_ref()
    case typeid_of(Multiplayer_Spawner): return multiplayer_spawner_name_ref()
    case typeid_of(Multiplayer_Synchronizer): return multiplayer_synchronizer_name_ref()
    case typeid_of(Mutex): return mutex_name_ref()
    case typeid_of(Native_Menu): return native_menu_name_ref()
    case typeid_of(Navigation_Agent2d): return navigation_agent2d_name_ref()
    case typeid_of(Navigation_Agent3d): return navigation_agent3d_name_ref()
    case typeid_of(Navigation_Link2d): return navigation_link2d_name_ref()
    case typeid_of(Navigation_Link3d): return navigation_link3d_name_ref()
    case typeid_of(Navigation_Mesh): return navigation_mesh_name_ref()
    case typeid_of(Navigation_Mesh_Generator): return navigation_mesh_generator_name_ref()
    case typeid_of(Navigation_Mesh_Source_Geometry_Data2d): return navigation_mesh_source_geometry_data2d_name_ref()
    case typeid_of(Navigation_Mesh_Source_Geometry_Data3d): return navigation_mesh_source_geometry_data3d_name_ref()
    case typeid_of(Navigation_Obstacle2d): return navigation_obstacle2d_name_ref()
    case typeid_of(Navigation_Obstacle3d): return navigation_obstacle3d_name_ref()
    case typeid_of(Navigation_Path_Query_Parameters2d): return navigation_path_query_parameters2d_name_ref()
    case typeid_of(Navigation_Path_Query_Parameters3d): return navigation_path_query_parameters3d_name_ref()
    case typeid_of(Navigation_Path_Query_Result2d): return navigation_path_query_result2d_name_ref()
    case typeid_of(Navigation_Path_Query_Result3d): return navigation_path_query_result3d_name_ref()
    case typeid_of(Navigation_Polygon): return navigation_polygon_name_ref()
    case typeid_of(Navigation_Region2d): return navigation_region2d_name_ref()
    case typeid_of(Navigation_Region3d): return navigation_region3d_name_ref()
    case typeid_of(Navigation_Server2d): return navigation_server2d_name_ref()
    case typeid_of(Navigation_Server2d_Manager): return navigation_server2d_manager_name_ref()
    case typeid_of(Navigation_Server3d): return navigation_server3d_name_ref()
    case typeid_of(Navigation_Server3d_Manager): return navigation_server3d_manager_name_ref()
    case typeid_of(Nine_Patch_Rect): return nine_patch_rect_name_ref()
    case typeid_of(Node): return node_name_ref()
    case typeid_of(Node2d): return node2d_name_ref()
    case typeid_of(Node3d): return node3d_name_ref()
    case typeid_of(Node3d_Gizmo): return node3d_gizmo_name_ref()
    case typeid_of(Noise): return noise_name_ref()
    case typeid_of(Noise_Texture2d): return noise_texture2d_name_ref()
    case typeid_of(Noise_Texture3d): return noise_texture3d_name_ref()
    case typeid_of(Orm_Material3d): return orm_material3d_name_ref()
    case typeid_of(Os): return os_name_ref()
    case typeid_of(Occluder3d): return occluder3d_name_ref()
    case typeid_of(Occluder_Instance3d): return occluder_instance3d_name_ref()
    case typeid_of(Occluder_Polygon2d): return occluder_polygon2d_name_ref()
    case typeid_of(Offline_Multiplayer_Peer): return offline_multiplayer_peer_name_ref()
    case typeid_of(Ogg_Packet_Sequence): return ogg_packet_sequence_name_ref()
    case typeid_of(Ogg_Packet_Sequence_Playback): return ogg_packet_sequence_playback_name_ref()
    case typeid_of(Omni_Light3d): return omni_light3d_name_ref()
    case typeid_of(Open_Xrapi_Extension): return open_xrapi_extension_name_ref()
    case typeid_of(Open_Xr_Action): return open_xr_action_name_ref()
    case typeid_of(Open_Xr_Action_Binding_Modifier): return open_xr_action_binding_modifier_name_ref()
    case typeid_of(Open_Xr_Action_Map): return open_xr_action_map_name_ref()
    case typeid_of(Open_Xr_Action_Set): return open_xr_action_set_name_ref()
    case typeid_of(Open_Xr_Analog_Threshold_Modifier): return open_xr_analog_threshold_modifier_name_ref()
    case typeid_of(Open_Xr_Anchor_Tracker): return open_xr_anchor_tracker_name_ref()
    case typeid_of(Open_Xr_Android_Thread_Settings_Extension): return open_xr_android_thread_settings_extension_name_ref()
    case typeid_of(Open_Xr_Binding_Modifier): return open_xr_binding_modifier_name_ref()
    case typeid_of(Open_Xr_Binding_Modifier_Editor): return open_xr_binding_modifier_editor_name_ref()
    case typeid_of(Open_Xr_Composition_Layer): return open_xr_composition_layer_name_ref()
    case typeid_of(Open_Xr_Composition_Layer_Cylinder): return open_xr_composition_layer_cylinder_name_ref()
    case typeid_of(Open_Xr_Composition_Layer_Equirect): return open_xr_composition_layer_equirect_name_ref()
    case typeid_of(Open_Xr_Composition_Layer_Quad): return open_xr_composition_layer_quad_name_ref()
    case typeid_of(Open_Xr_Dpad_Binding_Modifier): return open_xr_dpad_binding_modifier_name_ref()
    case typeid_of(Open_Xr_Extension_Wrapper): return open_xr_extension_wrapper_name_ref()
    case typeid_of(Open_Xr_Extension_Wrapper_Extension): return open_xr_extension_wrapper_extension_name_ref()
    case typeid_of(Open_Xr_Foveated_Inset_Viewport): return open_xr_foveated_inset_viewport_name_ref()
    case typeid_of(Open_Xr_Frame_Synthesis_Extension): return open_xr_frame_synthesis_extension_name_ref()
    case typeid_of(Open_Xr_Future_Extension): return open_xr_future_extension_name_ref()
    case typeid_of(Open_Xr_Future_Result): return open_xr_future_result_name_ref()
    case typeid_of(Open_Xr_Hand): return open_xr_hand_name_ref()
    case typeid_of(Open_Xr_Haptic_Base): return open_xr_haptic_base_name_ref()
    case typeid_of(Open_Xr_Haptic_Vibration): return open_xr_haptic_vibration_name_ref()
    case typeid_of(Open_Xrip_Binding): return open_xrip_binding_name_ref()
    case typeid_of(Open_Xrip_Binding_Modifier): return open_xrip_binding_modifier_name_ref()
    case typeid_of(Open_Xr_Interaction_Profile): return open_xr_interaction_profile_name_ref()
    case typeid_of(Open_Xr_Interaction_Profile_Editor): return open_xr_interaction_profile_editor_name_ref()
    case typeid_of(Open_Xr_Interaction_Profile_Editor_Base): return open_xr_interaction_profile_editor_base_name_ref()
    case typeid_of(Open_Xr_Interaction_Profile_Metadata): return open_xr_interaction_profile_metadata_name_ref()
    case typeid_of(Open_Xr_Interface): return open_xr_interface_name_ref()
    case typeid_of(Open_Xr_Marker_Tracker): return open_xr_marker_tracker_name_ref()
    case typeid_of(Open_Xr_Plane_Tracker): return open_xr_plane_tracker_name_ref()
    case typeid_of(Open_Xr_Render_Model): return open_xr_render_model_name_ref()
    case typeid_of(Open_Xr_Render_Model_Extension): return open_xr_render_model_extension_name_ref()
    case typeid_of(Open_Xr_Render_Model_Manager): return open_xr_render_model_manager_name_ref()
    case typeid_of(Open_Xr_Spatial_Anchor_Capability): return open_xr_spatial_anchor_capability_name_ref()
    case typeid_of(Open_Xr_Spatial_Capability_Configuration_Anchor): return open_xr_spatial_capability_configuration_anchor_name_ref()
    case typeid_of(Open_Xr_Spatial_Capability_Configuration_April_Tag): return open_xr_spatial_capability_configuration_april_tag_name_ref()
    case typeid_of(Open_Xr_Spatial_Capability_Configuration_Aruco): return open_xr_spatial_capability_configuration_aruco_name_ref()
    case typeid_of(Open_Xr_Spatial_Capability_Configuration_Base_Header): return open_xr_spatial_capability_configuration_base_header_name_ref()
    case typeid_of(Open_Xr_Spatial_Capability_Configuration_Micro_Qr_Code): return open_xr_spatial_capability_configuration_micro_qr_code_name_ref()
    case typeid_of(Open_Xr_Spatial_Capability_Configuration_Plane_Tracking): return open_xr_spatial_capability_configuration_plane_tracking_name_ref()
    case typeid_of(Open_Xr_Spatial_Capability_Configuration_Qr_Code): return open_xr_spatial_capability_configuration_qr_code_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Anchor_List): return open_xr_spatial_component_anchor_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Bounded2d_List): return open_xr_spatial_component_bounded2d_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Bounded3d_List): return open_xr_spatial_component_bounded3d_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Data): return open_xr_spatial_component_data_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Marker_List): return open_xr_spatial_component_marker_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Mesh2d_List): return open_xr_spatial_component_mesh2d_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Mesh3d_List): return open_xr_spatial_component_mesh3d_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Parent_List): return open_xr_spatial_component_parent_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Persistence_List): return open_xr_spatial_component_persistence_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Plane_Alignment_List): return open_xr_spatial_component_plane_alignment_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Plane_Semantic_Label_List): return open_xr_spatial_component_plane_semantic_label_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Component_Polygon2d_List): return open_xr_spatial_component_polygon2d_list_name_ref()
    case typeid_of(Open_Xr_Spatial_Container_Extension): return open_xr_spatial_container_extension_name_ref()
    case typeid_of(Open_Xr_Spatial_Container_Self_Rendering_Extension): return open_xr_spatial_container_self_rendering_extension_name_ref()
    case typeid_of(Open_Xr_Spatial_Container_State): return open_xr_spatial_container_state_name_ref()
    case typeid_of(Open_Xr_Spatial_Context_Persistence_Config): return open_xr_spatial_context_persistence_config_name_ref()
    case typeid_of(Open_Xr_Spatial_Entity_Extension): return open_xr_spatial_entity_extension_name_ref()
    case typeid_of(Open_Xr_Spatial_Entity_Tracker): return open_xr_spatial_entity_tracker_name_ref()
    case typeid_of(Open_Xr_Spatial_Marker_Tracking_Capability): return open_xr_spatial_marker_tracking_capability_name_ref()
    case typeid_of(Open_Xr_Spatial_Plane_Tracking_Capability): return open_xr_spatial_plane_tracking_capability_name_ref()
    case typeid_of(Open_Xr_Spatial_Query_Result_Data): return open_xr_spatial_query_result_data_name_ref()
    case typeid_of(Open_Xr_Structure_Base): return open_xr_structure_base_name_ref()
    case typeid_of(Open_Xr_Visibility_Mask): return open_xr_visibility_mask_name_ref()
    case typeid_of(Optimized_Translation): return optimized_translation_name_ref()
    case typeid_of(Option_Button): return option_button_name_ref()
    case typeid_of(Pck_Packer): return pck_packer_name_ref()
    case typeid_of(Packed_Data_Container): return packed_data_container_name_ref()
    case typeid_of(Packed_Data_Container_Ref): return packed_data_container_ref_name_ref()
    case typeid_of(Packed_Scene): return packed_scene_name_ref()
    case typeid_of(Packet_Peer): return packet_peer_name_ref()
    case typeid_of(Packet_Peer_Dtls): return packet_peer_dtls_name_ref()
    case typeid_of(Packet_Peer_Extension): return packet_peer_extension_name_ref()
    case typeid_of(Packet_Peer_Stream): return packet_peer_stream_name_ref()
    case typeid_of(Packet_Peer_Udp): return packet_peer_udp_name_ref()
    case typeid_of(Panel): return panel_name_ref()
    case typeid_of(Panel_Container): return panel_container_name_ref()
    case typeid_of(Panorama_Sky_Material): return panorama_sky_material_name_ref()
    case typeid_of(Parallax2d): return parallax2d_name_ref()
    case typeid_of(Parallax_Background): return parallax_background_name_ref()
    case typeid_of(Parallax_Layer): return parallax_layer_name_ref()
    case typeid_of(Particle_Process_Material): return particle_process_material_name_ref()
    case typeid_of(Path2d): return path2d_name_ref()
    case typeid_of(Path3d): return path3d_name_ref()
    case typeid_of(Path_Follow2d): return path_follow2d_name_ref()
    case typeid_of(Path_Follow3d): return path_follow3d_name_ref()
    case typeid_of(Performance): return performance_name_ref()
    case typeid_of(Physical_Bone2d): return physical_bone2d_name_ref()
    case typeid_of(Physical_Bone3d): return physical_bone3d_name_ref()
    case typeid_of(Physical_Bone_Simulator3d): return physical_bone_simulator3d_name_ref()
    case typeid_of(Physical_Sky_Material): return physical_sky_material_name_ref()
    case typeid_of(Physics_Body2d): return physics_body2d_name_ref()
    case typeid_of(Physics_Body3d): return physics_body3d_name_ref()
    case typeid_of(Physics_Cast_Motion_Result2d): return physics_cast_motion_result2d_name_ref()
    case typeid_of(Physics_Cast_Motion_Result3d): return physics_cast_motion_result3d_name_ref()
    case typeid_of(Physics_Collide_Shape_Result2d): return physics_collide_shape_result2d_name_ref()
    case typeid_of(Physics_Collide_Shape_Result3d): return physics_collide_shape_result3d_name_ref()
    case typeid_of(Physics_Direct_Body_State2d): return physics_direct_body_state2d_name_ref()
    case typeid_of(Physics_Direct_Body_State2d_Extension): return physics_direct_body_state2d_extension_name_ref()
    case typeid_of(Physics_Direct_Body_State3d): return physics_direct_body_state3d_name_ref()
    case typeid_of(Physics_Direct_Body_State3d_Extension): return physics_direct_body_state3d_extension_name_ref()
    case typeid_of(Physics_Direct_Space_State2d): return physics_direct_space_state2d_name_ref()
    case typeid_of(Physics_Direct_Space_State2d_Extension): return physics_direct_space_state2d_extension_name_ref()
    case typeid_of(Physics_Direct_Space_State3d): return physics_direct_space_state3d_name_ref()
    case typeid_of(Physics_Direct_Space_State3d_Extension): return physics_direct_space_state3d_extension_name_ref()
    case typeid_of(Physics_Get_Rest_Info_Result2d): return physics_get_rest_info_result2d_name_ref()
    case typeid_of(Physics_Get_Rest_Info_Result3d): return physics_get_rest_info_result3d_name_ref()
    case typeid_of(Physics_Intersect_Point_Result2d): return physics_intersect_point_result2d_name_ref()
    case typeid_of(Physics_Intersect_Point_Result3d): return physics_intersect_point_result3d_name_ref()
    case typeid_of(Physics_Intersect_Ray_Result2d): return physics_intersect_ray_result2d_name_ref()
    case typeid_of(Physics_Intersect_Ray_Result3d): return physics_intersect_ray_result3d_name_ref()
    case typeid_of(Physics_Intersect_Shape_Result2d): return physics_intersect_shape_result2d_name_ref()
    case typeid_of(Physics_Intersect_Shape_Result3d): return physics_intersect_shape_result3d_name_ref()
    case typeid_of(Physics_Material): return physics_material_name_ref()
    case typeid_of(Physics_Point_Query_Parameters2d): return physics_point_query_parameters2d_name_ref()
    case typeid_of(Physics_Point_Query_Parameters3d): return physics_point_query_parameters3d_name_ref()
    case typeid_of(Physics_Ray_Query_Parameters2d): return physics_ray_query_parameters2d_name_ref()
    case typeid_of(Physics_Ray_Query_Parameters3d): return physics_ray_query_parameters3d_name_ref()
    case typeid_of(Physics_Server2d): return physics_server2d_name_ref()
    case typeid_of(Physics_Server2d_Extension): return physics_server2d_extension_name_ref()
    case typeid_of(Physics_Server2d_Manager): return physics_server2d_manager_name_ref()
    case typeid_of(Physics_Server3d): return physics_server3d_name_ref()
    case typeid_of(Physics_Server3d_Extension): return physics_server3d_extension_name_ref()
    case typeid_of(Physics_Server3d_Manager): return physics_server3d_manager_name_ref()
    case typeid_of(Physics_Server3d_Rendering_Server_Handler): return physics_server3d_rendering_server_handler_name_ref()
    case typeid_of(Physics_Shape_Query_Parameters2d): return physics_shape_query_parameters2d_name_ref()
    case typeid_of(Physics_Shape_Query_Parameters3d): return physics_shape_query_parameters3d_name_ref()
    case typeid_of(Physics_Test_Motion_Parameters2d): return physics_test_motion_parameters2d_name_ref()
    case typeid_of(Physics_Test_Motion_Parameters3d): return physics_test_motion_parameters3d_name_ref()
    case typeid_of(Physics_Test_Motion_Result2d): return physics_test_motion_result2d_name_ref()
    case typeid_of(Physics_Test_Motion_Result3d): return physics_test_motion_result3d_name_ref()
    case typeid_of(Pin_Joint2d): return pin_joint2d_name_ref()
    case typeid_of(Pin_Joint3d): return pin_joint3d_name_ref()
    case typeid_of(Placeholder_Cubemap): return placeholder_cubemap_name_ref()
    case typeid_of(Placeholder_Cubemap_Array): return placeholder_cubemap_array_name_ref()
    case typeid_of(Placeholder_Material): return placeholder_material_name_ref()
    case typeid_of(Placeholder_Mesh): return placeholder_mesh_name_ref()
    case typeid_of(Placeholder_Texture2d): return placeholder_texture2d_name_ref()
    case typeid_of(Placeholder_Texture2d_Array): return placeholder_texture2d_array_name_ref()
    case typeid_of(Placeholder_Texture3d): return placeholder_texture3d_name_ref()
    case typeid_of(Placeholder_Texture_Layered): return placeholder_texture_layered_name_ref()
    case typeid_of(Plane_Mesh): return plane_mesh_name_ref()
    case typeid_of(Point_Light2d): return point_light2d_name_ref()
    case typeid_of(Point_Mesh): return point_mesh_name_ref()
    case typeid_of(Polygon2d): return polygon2d_name_ref()
    case typeid_of(Polygon_Occluder3d): return polygon_occluder3d_name_ref()
    case typeid_of(Polygon_Path_Finder): return polygon_path_finder_name_ref()
    case typeid_of(Popup): return popup_name_ref()
    case typeid_of(Popup_Menu): return popup_menu_name_ref()
    case typeid_of(Popup_Panel): return popup_panel_name_ref()
    case typeid_of(Portable_Compressed_Texture2d): return portable_compressed_texture2d_name_ref()
    case typeid_of(Primitive_Mesh): return primitive_mesh_name_ref()
    case typeid_of(Prism_Mesh): return prism_mesh_name_ref()
    case typeid_of(Procedural_Sky_Material): return procedural_sky_material_name_ref()
    case typeid_of(Progress_Bar): return progress_bar_name_ref()
    case typeid_of(Project_Settings): return project_settings_name_ref()
    case typeid_of(Property_Tweener): return property_tweener_name_ref()
    case typeid_of(Quad_Mesh): return quad_mesh_name_ref()
    case typeid_of(Quad_Occluder3d): return quad_occluder3d_name_ref()
    case typeid_of(Rd_Acceleration_Structure_Geometry): return rd_acceleration_structure_geometry_name_ref()
    case typeid_of(Rd_Acceleration_Structure_Instance): return rd_acceleration_structure_instance_name_ref()
    case typeid_of(Rd_Attachment_Format): return rd_attachment_format_name_ref()
    case typeid_of(Rd_Framebuffer_Pass): return rd_framebuffer_pass_name_ref()
    case typeid_of(Rd_Hit_Group): return rd_hit_group_name_ref()
    case typeid_of(Rd_Pipeline_Color_Blend_State): return rd_pipeline_color_blend_state_name_ref()
    case typeid_of(Rd_Pipeline_Color_Blend_State_Attachment): return rd_pipeline_color_blend_state_attachment_name_ref()
    case typeid_of(Rd_Pipeline_Depth_Stencil_State): return rd_pipeline_depth_stencil_state_name_ref()
    case typeid_of(Rd_Pipeline_Multisample_State): return rd_pipeline_multisample_state_name_ref()
    case typeid_of(Rd_Pipeline_Rasterization_State): return rd_pipeline_rasterization_state_name_ref()
    case typeid_of(Rd_Pipeline_Shader): return rd_pipeline_shader_name_ref()
    case typeid_of(Rd_Pipeline_Specialization_Constant): return rd_pipeline_specialization_constant_name_ref()
    case typeid_of(Rd_Sampler_State): return rd_sampler_state_name_ref()
    case typeid_of(Rd_Shader_File): return rd_shader_file_name_ref()
    case typeid_of(Rd_Shader_Spirv): return rd_shader_spirv_name_ref()
    case typeid_of(Rd_Shader_Source): return rd_shader_source_name_ref()
    case typeid_of(Rd_Texture_Format): return rd_texture_format_name_ref()
    case typeid_of(Rd_Texture_View): return rd_texture_view_name_ref()
    case typeid_of(Rd_Uniform): return rd_uniform_name_ref()
    case typeid_of(Rd_Vertex_Attribute): return rd_vertex_attribute_name_ref()
    case typeid_of(Random_Number_Generator): return random_number_generator_name_ref()
    case typeid_of(Range): return range_name_ref()
    case typeid_of(Ray_Cast2d): return ray_cast2d_name_ref()
    case typeid_of(Ray_Cast3d): return ray_cast3d_name_ref()
    case typeid_of(Rectangle_Shape2d): return rectangle_shape2d_name_ref()
    case typeid_of(Reference_Rect): return reference_rect_name_ref()
    case typeid_of(Reflection_Probe): return reflection_probe_name_ref()
    case typeid_of(Reg_Ex): return reg_ex_name_ref()
    case typeid_of(Reg_Ex_Match): return reg_ex_match_name_ref()
    case typeid_of(Remote_Transform2d): return remote_transform2d_name_ref()
    case typeid_of(Remote_Transform3d): return remote_transform3d_name_ref()
    case typeid_of(Render_Data): return render_data_name_ref()
    case typeid_of(Render_Data_Extension): return render_data_extension_name_ref()
    case typeid_of(Render_Data_Rd): return render_data_rd_name_ref()
    case typeid_of(Render_Scene_Buffers): return render_scene_buffers_name_ref()
    case typeid_of(Render_Scene_Buffers_Configuration): return render_scene_buffers_configuration_name_ref()
    case typeid_of(Render_Scene_Buffers_Extension): return render_scene_buffers_extension_name_ref()
    case typeid_of(Render_Scene_Buffers_Rd): return render_scene_buffers_rd_name_ref()
    case typeid_of(Render_Scene_Data): return render_scene_data_name_ref()
    case typeid_of(Render_Scene_Data_Extension): return render_scene_data_extension_name_ref()
    case typeid_of(Render_Scene_Data_Rd): return render_scene_data_rd_name_ref()
    case typeid_of(Rendering_Device): return rendering_device_name_ref()
    case typeid_of(Rendering_Server): return rendering_server_name_ref()
    case typeid_of(Resource): return resource_name_ref()
    case typeid_of(Resource_Format_Loader): return resource_format_loader_name_ref()
    case typeid_of(Resource_Format_Saver): return resource_format_saver_name_ref()
    case typeid_of(Resource_Importer): return resource_importer_name_ref()
    case typeid_of(Resource_Importer_Bm_Font): return resource_importer_bm_font_name_ref()
    case typeid_of(Resource_Importer_Bit_Map): return resource_importer_bit_map_name_ref()
    case typeid_of(Resource_Importer_Csv_Translation): return resource_importer_csv_translation_name_ref()
    case typeid_of(Resource_Importer_Dynamic_Font): return resource_importer_dynamic_font_name_ref()
    case typeid_of(Resource_Importer_Image): return resource_importer_image_name_ref()
    case typeid_of(Resource_Importer_Image_Font): return resource_importer_image_font_name_ref()
    case typeid_of(Resource_Importer_Layered_Texture): return resource_importer_layered_texture_name_ref()
    case typeid_of(Resource_Importer_Mp3): return resource_importer_mp3_name_ref()
    case typeid_of(Resource_Importer_Obj): return resource_importer_obj_name_ref()
    case typeid_of(Resource_Importer_Ogg_Vorbis): return resource_importer_ogg_vorbis_name_ref()
    case typeid_of(Resource_Importer_Svg): return resource_importer_svg_name_ref()
    case typeid_of(Resource_Importer_Scene): return resource_importer_scene_name_ref()
    case typeid_of(Resource_Importer_Shader_File): return resource_importer_shader_file_name_ref()
    case typeid_of(Resource_Importer_Streamed_Texture): return resource_importer_streamed_texture_name_ref()
    case typeid_of(Resource_Importer_Texture): return resource_importer_texture_name_ref()
    case typeid_of(Resource_Importer_Texture_Atlas): return resource_importer_texture_atlas_name_ref()
    case typeid_of(Resource_Importer_Wav): return resource_importer_wav_name_ref()
    case typeid_of(Resource_Loader): return resource_loader_name_ref()
    case typeid_of(Resource_Preloader): return resource_preloader_name_ref()
    case typeid_of(Resource_Saver): return resource_saver_name_ref()
    case typeid_of(Resource_Uid): return resource_uid_name_ref()
    case typeid_of(Retarget_Modifier3d): return retarget_modifier3d_name_ref()
    case typeid_of(Ribbon_Trail_Mesh): return ribbon_trail_mesh_name_ref()
    case typeid_of(Rich_Text_Effect): return rich_text_effect_name_ref()
    case typeid_of(Rich_Text_Label): return rich_text_label_name_ref()
    case typeid_of(Rigid_Body2d): return rigid_body2d_name_ref()
    case typeid_of(Rigid_Body3d): return rigid_body3d_name_ref()
    case typeid_of(Root_Motion_View): return root_motion_view_name_ref()
    case typeid_of(Scene_Multiplayer): return scene_multiplayer_name_ref()
    case typeid_of(Scene_Paint2d_Editor): return scene_paint2d_editor_name_ref()
    case typeid_of(Scene_Replication_Config): return scene_replication_config_name_ref()
    case typeid_of(Scene_State): return scene_state_name_ref()
    case typeid_of(Scene_Tree): return scene_tree_name_ref()
    case typeid_of(Scene_Tree_Timer): return scene_tree_timer_name_ref()
    case typeid_of(Script): return script_name_ref()
    case typeid_of(Script_Backtrace): return script_backtrace_name_ref()
    case typeid_of(Script_Create_Dialog): return script_create_dialog_name_ref()
    case typeid_of(Script_Editor): return script_editor_name_ref()
    case typeid_of(Script_Editor_Base): return script_editor_base_name_ref()
    case typeid_of(Script_Extension): return script_extension_name_ref()
    case typeid_of(Script_Language): return script_language_name_ref()
    case typeid_of(Script_Language_Extension): return script_language_extension_name_ref()
    case typeid_of(Scroll_Bar): return scroll_bar_name_ref()
    case typeid_of(Scroll_Container): return scroll_container_name_ref()
    case typeid_of(Segment_Shape2d): return segment_shape2d_name_ref()
    case typeid_of(Semaphore): return semaphore_name_ref()
    case typeid_of(Separation_Ray_Shape2d): return separation_ray_shape2d_name_ref()
    case typeid_of(Separation_Ray_Shape3d): return separation_ray_shape3d_name_ref()
    case typeid_of(Separator): return separator_name_ref()
    case typeid_of(Shader): return shader_name_ref()
    case typeid_of(Shader_Globals_Override): return shader_globals_override_name_ref()
    case typeid_of(Shader_Include): return shader_include_name_ref()
    case typeid_of(Shader_Include_Db): return shader_include_db_name_ref()
    case typeid_of(Shader_Material): return shader_material_name_ref()
    case typeid_of(Shape2d): return shape2d_name_ref()
    case typeid_of(Shape3d): return shape3d_name_ref()
    case typeid_of(Shape_Cast2d): return shape_cast2d_name_ref()
    case typeid_of(Shape_Cast3d): return shape_cast3d_name_ref()
    case typeid_of(Shortcut): return shortcut_name_ref()
    case typeid_of(Skeleton2d): return skeleton2d_name_ref()
    case typeid_of(Skeleton3d): return skeleton3d_name_ref()
    case typeid_of(Skeleton_Ik3d): return skeleton_ik3d_name_ref()
    case typeid_of(Skeleton_Modification2d): return skeleton_modification2d_name_ref()
    case typeid_of(Skeleton_Modification2dccdik): return skeleton_modification2dccdik_name_ref()
    case typeid_of(Skeleton_Modification2dfabrik): return skeleton_modification2dfabrik_name_ref()
    case typeid_of(Skeleton_Modification2d_Jiggle): return skeleton_modification2d_jiggle_name_ref()
    case typeid_of(Skeleton_Modification2d_Look_At): return skeleton_modification2d_look_at_name_ref()
    case typeid_of(Skeleton_Modification2d_Physical_Bones): return skeleton_modification2d_physical_bones_name_ref()
    case typeid_of(Skeleton_Modification2d_Stack_Holder): return skeleton_modification2d_stack_holder_name_ref()
    case typeid_of(Skeleton_Modification2d_Two_Bone_Ik): return skeleton_modification2d_two_bone_ik_name_ref()
    case typeid_of(Skeleton_Modification_Stack2d): return skeleton_modification_stack2d_name_ref()
    case typeid_of(Skeleton_Modifier3d): return skeleton_modifier3d_name_ref()
    case typeid_of(Skeleton_Profile): return skeleton_profile_name_ref()
    case typeid_of(Skeleton_Profile_Humanoid): return skeleton_profile_humanoid_name_ref()
    case typeid_of(Skin): return skin_name_ref()
    case typeid_of(Skin_Reference): return skin_reference_name_ref()
    case typeid_of(Sky): return sky_name_ref()
    case typeid_of(Slider): return slider_name_ref()
    case typeid_of(Slider_Joint3d): return slider_joint3d_name_ref()
    case typeid_of(Socket_Server): return socket_server_name_ref()
    case typeid_of(Soft_Body3d): return soft_body3d_name_ref()
    case typeid_of(Sphere_Mesh): return sphere_mesh_name_ref()
    case typeid_of(Sphere_Occluder3d): return sphere_occluder3d_name_ref()
    case typeid_of(Sphere_Shape3d): return sphere_shape3d_name_ref()
    case typeid_of(Spin_Box): return spin_box_name_ref()
    case typeid_of(Spline_Ik3d): return spline_ik3d_name_ref()
    case typeid_of(Split_Container): return split_container_name_ref()
    case typeid_of(Spot_Light3d): return spot_light3d_name_ref()
    case typeid_of(Spring_Arm3d): return spring_arm3d_name_ref()
    case typeid_of(Spring_Bone_Collision3d): return spring_bone_collision3d_name_ref()
    case typeid_of(Spring_Bone_Collision_Capsule3d): return spring_bone_collision_capsule3d_name_ref()
    case typeid_of(Spring_Bone_Collision_Plane3d): return spring_bone_collision_plane3d_name_ref()
    case typeid_of(Spring_Bone_Collision_Sphere3d): return spring_bone_collision_sphere3d_name_ref()
    case typeid_of(Spring_Bone_Simulator3d): return spring_bone_simulator3d_name_ref()
    case typeid_of(Sprite2d): return sprite2d_name_ref()
    case typeid_of(Sprite3d): return sprite3d_name_ref()
    case typeid_of(Sprite_Base3d): return sprite_base3d_name_ref()
    case typeid_of(Sprite_Frames): return sprite_frames_name_ref()
    case typeid_of(Standard_Material3d): return standard_material3d_name_ref()
    case typeid_of(Static_Body2d): return static_body2d_name_ref()
    case typeid_of(Static_Body3d): return static_body3d_name_ref()
    case typeid_of(Status_Indicator): return status_indicator_name_ref()
    case typeid_of(Stream_Peer): return stream_peer_name_ref()
    case typeid_of(Stream_Peer_Buffer): return stream_peer_buffer_name_ref()
    case typeid_of(Stream_Peer_Extension): return stream_peer_extension_name_ref()
    case typeid_of(Stream_Peer_Gzip): return stream_peer_gzip_name_ref()
    case typeid_of(Stream_Peer_Socket): return stream_peer_socket_name_ref()
    case typeid_of(Stream_Peer_Tcp): return stream_peer_tcp_name_ref()
    case typeid_of(Stream_Peer_Tls): return stream_peer_tls_name_ref()
    case typeid_of(Stream_Peer_Uds): return stream_peer_uds_name_ref()
    case typeid_of(Streamed_Texture2d): return streamed_texture2d_name_ref()
    case typeid_of(Style_Box): return style_box_name_ref()
    case typeid_of(Style_Box_Empty): return style_box_empty_name_ref()
    case typeid_of(Style_Box_Flat): return style_box_flat_name_ref()
    case typeid_of(Style_Box_Line): return style_box_line_name_ref()
    case typeid_of(Style_Box_Texture): return style_box_texture_name_ref()
    case typeid_of(Sub_Viewport): return sub_viewport_name_ref()
    case typeid_of(Sub_Viewport_Container): return sub_viewport_container_name_ref()
    case typeid_of(Subtween_Tweener): return subtween_tweener_name_ref()
    case typeid_of(Surface_Tool): return surface_tool_name_ref()
    case typeid_of(Syntax_Highlighter): return syntax_highlighter_name_ref()
    case typeid_of(System_Font): return system_font_name_ref()
    case typeid_of(Tcp_Server): return tcp_server_name_ref()
    case typeid_of(Tls_Options): return tls_options_name_ref()
    case typeid_of(Tab_Bar): return tab_bar_name_ref()
    case typeid_of(Tab_Container): return tab_container_name_ref()
    case typeid_of(Text_Edit): return text_edit_name_ref()
    case typeid_of(Text_Line): return text_line_name_ref()
    case typeid_of(Text_Mesh): return text_mesh_name_ref()
    case typeid_of(Text_Paragraph): return text_paragraph_name_ref()
    case typeid_of(Text_Server): return text_server_name_ref()
    case typeid_of(Text_Server_Advanced): return text_server_advanced_name_ref()
    case typeid_of(Text_Server_Dummy): return text_server_dummy_name_ref()
    case typeid_of(Text_Server_Extension): return text_server_extension_name_ref()
    case typeid_of(Text_Server_Manager): return text_server_manager_name_ref()
    case typeid_of(Texture): return texture_name_ref()
    case typeid_of(Texture2d): return texture2d_name_ref()
    case typeid_of(Texture2d_Array): return texture2d_array_name_ref()
    case typeid_of(Texture2d_Array_Rd): return texture2d_array_rd_name_ref()
    case typeid_of(Texture2drd): return texture2drd_name_ref()
    case typeid_of(Texture3d): return texture3d_name_ref()
    case typeid_of(Texture3drd): return texture3drd_name_ref()
    case typeid_of(Texture_Button): return texture_button_name_ref()
    case typeid_of(Texture_Cubemap_Array_Rd): return texture_cubemap_array_rd_name_ref()
    case typeid_of(Texture_Cubemap_Rd): return texture_cubemap_rd_name_ref()
    case typeid_of(Texture_Layered): return texture_layered_name_ref()
    case typeid_of(Texture_Layered_Rd): return texture_layered_rd_name_ref()
    case typeid_of(Texture_Progress_Bar): return texture_progress_bar_name_ref()
    case typeid_of(Texture_Rect): return texture_rect_name_ref()
    case typeid_of(Texture_Streaming): return texture_streaming_name_ref()
    case typeid_of(Theme): return theme_name_ref()
    case typeid_of(Theme_Db): return theme_db_name_ref()
    case typeid_of(Thread): return thread_name_ref()
    case typeid_of(Tile_Data): return tile_data_name_ref()
    case typeid_of(Tile_Map): return tile_map_name_ref()
    case typeid_of(Tile_Map_Layer): return tile_map_layer_name_ref()
    case typeid_of(Tile_Map_Pattern): return tile_map_pattern_name_ref()
    case typeid_of(Tile_Set): return tile_set_name_ref()
    case typeid_of(Tile_Set_Atlas_Source): return tile_set_atlas_source_name_ref()
    case typeid_of(Tile_Set_Scenes_Collection_Source): return tile_set_scenes_collection_source_name_ref()
    case typeid_of(Tile_Set_Source): return tile_set_source_name_ref()
    case typeid_of(Time): return time_name_ref()
    case typeid_of(Timer): return timer_name_ref()
    case typeid_of(Torus_Mesh): return torus_mesh_name_ref()
    case typeid_of(Touch_Screen_Button): return touch_screen_button_name_ref()
    case typeid_of(Trail3d): return trail3d_name_ref()
    case typeid_of(Translation): return translation_name_ref()
    case typeid_of(Translation_Domain): return translation_domain_name_ref()
    case typeid_of(Translation_Server): return translation_server_name_ref()
    case typeid_of(Tree): return tree_name_ref()
    case typeid_of(Tree_Item): return tree_item_name_ref()
    case typeid_of(Triangle_Mesh): return triangle_mesh_name_ref()
    case typeid_of(Tube_Trail_Mesh): return tube_trail_mesh_name_ref()
    case typeid_of(Tween): return tween_name_ref()
    case typeid_of(Tweener): return tweener_name_ref()
    case typeid_of(Two_Bone_Ik3d): return two_bone_ik3d_name_ref()
    case typeid_of(Udp_Server): return udp_server_name_ref()
    case typeid_of(Uds_Server): return uds_server_name_ref()
    case typeid_of(Upnp): return upnp_name_ref()
    case typeid_of(Upnp_Device): return upnp_device_name_ref()
    case typeid_of(Undo_Redo): return undo_redo_name_ref()
    case typeid_of(Uniform_Set_Cache_Rd): return uniform_set_cache_rd_name_ref()
    case typeid_of(V_Box_Container): return v_box_container_name_ref()
    case typeid_of(V_Flow_Container): return v_flow_container_name_ref()
    case typeid_of(V_Scroll_Bar): return v_scroll_bar_name_ref()
    case typeid_of(V_Separator): return v_separator_name_ref()
    case typeid_of(V_Slider): return v_slider_name_ref()
    case typeid_of(V_Split_Container): return v_split_container_name_ref()
    case typeid_of(Vehicle_Body3d): return vehicle_body3d_name_ref()
    case typeid_of(Vehicle_Wheel3d): return vehicle_wheel3d_name_ref()
    case typeid_of(Video_Stream): return video_stream_name_ref()
    case typeid_of(Video_Stream_Playback): return video_stream_playback_name_ref()
    case typeid_of(Video_Stream_Player): return video_stream_player_name_ref()
    case typeid_of(Video_Stream_Theora): return video_stream_theora_name_ref()
    case typeid_of(Viewport): return viewport_name_ref()
    case typeid_of(Viewport_Texture): return viewport_texture_name_ref()
    case typeid_of(Virtual_Joystick): return virtual_joystick_name_ref()
    case typeid_of(Visible_On_Screen_Enabler2d): return visible_on_screen_enabler2d_name_ref()
    case typeid_of(Visible_On_Screen_Enabler3d): return visible_on_screen_enabler3d_name_ref()
    case typeid_of(Visible_On_Screen_Notifier2d): return visible_on_screen_notifier2d_name_ref()
    case typeid_of(Visible_On_Screen_Notifier3d): return visible_on_screen_notifier3d_name_ref()
    case typeid_of(Visual_Instance3d): return visual_instance3d_name_ref()
    case typeid_of(Visual_Shader): return visual_shader_name_ref()
    case typeid_of(Visual_Shader_Group): return visual_shader_group_name_ref()
    case typeid_of(Visual_Shader_Node): return visual_shader_node_name_ref()
    case typeid_of(Visual_Shader_Node_Billboard): return visual_shader_node_billboard_name_ref()
    case typeid_of(Visual_Shader_Node_Boolean_Constant): return visual_shader_node_boolean_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Boolean_Parameter): return visual_shader_node_boolean_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Clamp): return visual_shader_node_clamp_name_ref()
    case typeid_of(Visual_Shader_Node_Color_Constant): return visual_shader_node_color_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Color_Func): return visual_shader_node_color_func_name_ref()
    case typeid_of(Visual_Shader_Node_Color_Op): return visual_shader_node_color_op_name_ref()
    case typeid_of(Visual_Shader_Node_Color_Parameter): return visual_shader_node_color_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Comment): return visual_shader_node_comment_name_ref()
    case typeid_of(Visual_Shader_Node_Compare): return visual_shader_node_compare_name_ref()
    case typeid_of(Visual_Shader_Node_Constant): return visual_shader_node_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Cubemap): return visual_shader_node_cubemap_name_ref()
    case typeid_of(Visual_Shader_Node_Cubemap_Parameter): return visual_shader_node_cubemap_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Curve_Texture): return visual_shader_node_curve_texture_name_ref()
    case typeid_of(Visual_Shader_Node_Curve_Xyz_Texture): return visual_shader_node_curve_xyz_texture_name_ref()
    case typeid_of(Visual_Shader_Node_Custom): return visual_shader_node_custom_name_ref()
    case typeid_of(Visual_Shader_Node_Derivative_Func): return visual_shader_node_derivative_func_name_ref()
    case typeid_of(Visual_Shader_Node_Determinant): return visual_shader_node_determinant_name_ref()
    case typeid_of(Visual_Shader_Node_Distance_Fade): return visual_shader_node_distance_fade_name_ref()
    case typeid_of(Visual_Shader_Node_Dot_Product): return visual_shader_node_dot_product_name_ref()
    case typeid_of(Visual_Shader_Node_Expression): return visual_shader_node_expression_name_ref()
    case typeid_of(Visual_Shader_Node_Face_Forward): return visual_shader_node_face_forward_name_ref()
    case typeid_of(Visual_Shader_Node_Float_Constant): return visual_shader_node_float_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Float_Func): return visual_shader_node_float_func_name_ref()
    case typeid_of(Visual_Shader_Node_Float_Op): return visual_shader_node_float_op_name_ref()
    case typeid_of(Visual_Shader_Node_Float_Parameter): return visual_shader_node_float_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Frame): return visual_shader_node_frame_name_ref()
    case typeid_of(Visual_Shader_Node_Fresnel): return visual_shader_node_fresnel_name_ref()
    case typeid_of(Visual_Shader_Node_Global_Expression): return visual_shader_node_global_expression_name_ref()
    case typeid_of(Visual_Shader_Node_Group): return visual_shader_node_group_name_ref()
    case typeid_of(Visual_Shader_Node_Group_Base): return visual_shader_node_group_base_name_ref()
    case typeid_of(Visual_Shader_Node_Group_Input): return visual_shader_node_group_input_name_ref()
    case typeid_of(Visual_Shader_Node_Group_Output): return visual_shader_node_group_output_name_ref()
    case typeid_of(Visual_Shader_Node_If): return visual_shader_node_if_name_ref()
    case typeid_of(Visual_Shader_Node_Input): return visual_shader_node_input_name_ref()
    case typeid_of(Visual_Shader_Node_Int_Constant): return visual_shader_node_int_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Int_Func): return visual_shader_node_int_func_name_ref()
    case typeid_of(Visual_Shader_Node_Int_Op): return visual_shader_node_int_op_name_ref()
    case typeid_of(Visual_Shader_Node_Int_Parameter): return visual_shader_node_int_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Is): return visual_shader_node_is_name_ref()
    case typeid_of(Visual_Shader_Node_Linear_Scene_Depth): return visual_shader_node_linear_scene_depth_name_ref()
    case typeid_of(Visual_Shader_Node_Mix): return visual_shader_node_mix_name_ref()
    case typeid_of(Visual_Shader_Node_Multiply_Add): return visual_shader_node_multiply_add_name_ref()
    case typeid_of(Visual_Shader_Node_Outer_Product): return visual_shader_node_outer_product_name_ref()
    case typeid_of(Visual_Shader_Node_Output): return visual_shader_node_output_name_ref()
    case typeid_of(Visual_Shader_Node_Parameter): return visual_shader_node_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Parameter_Ref): return visual_shader_node_parameter_ref_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Accelerator): return visual_shader_node_particle_accelerator_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Box_Emitter): return visual_shader_node_particle_box_emitter_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Cone_Velocity): return visual_shader_node_particle_cone_velocity_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Emit): return visual_shader_node_particle_emit_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Emitter): return visual_shader_node_particle_emitter_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Mesh_Emitter): return visual_shader_node_particle_mesh_emitter_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Multiply_By_Axis_Angle): return visual_shader_node_particle_multiply_by_axis_angle_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Output): return visual_shader_node_particle_output_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Randomness): return visual_shader_node_particle_randomness_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Ring_Emitter): return visual_shader_node_particle_ring_emitter_name_ref()
    case typeid_of(Visual_Shader_Node_Particle_Sphere_Emitter): return visual_shader_node_particle_sphere_emitter_name_ref()
    case typeid_of(Visual_Shader_Node_Proximity_Fade): return visual_shader_node_proximity_fade_name_ref()
    case typeid_of(Visual_Shader_Node_Random_Range): return visual_shader_node_random_range_name_ref()
    case typeid_of(Visual_Shader_Node_Remap): return visual_shader_node_remap_name_ref()
    case typeid_of(Visual_Shader_Node_Reroute): return visual_shader_node_reroute_name_ref()
    case typeid_of(Visual_Shader_Node_Resizable_Base): return visual_shader_node_resizable_base_name_ref()
    case typeid_of(Visual_Shader_Node_Rotation_By_Axis): return visual_shader_node_rotation_by_axis_name_ref()
    case typeid_of(Visual_Shader_Node_Sdf_Raymarch): return visual_shader_node_sdf_raymarch_name_ref()
    case typeid_of(Visual_Shader_Node_Sdf_To_Screen_Uv): return visual_shader_node_sdf_to_screen_uv_name_ref()
    case typeid_of(Visual_Shader_Node_Sample3d): return visual_shader_node_sample3d_name_ref()
    case typeid_of(Visual_Shader_Node_Screen_Normal_World_Space): return visual_shader_node_screen_normal_world_space_name_ref()
    case typeid_of(Visual_Shader_Node_Screen_Uv_To_Sdf): return visual_shader_node_screen_uv_to_sdf_name_ref()
    case typeid_of(Visual_Shader_Node_Smooth_Step): return visual_shader_node_smooth_step_name_ref()
    case typeid_of(Visual_Shader_Node_Step): return visual_shader_node_step_name_ref()
    case typeid_of(Visual_Shader_Node_Switch): return visual_shader_node_switch_name_ref()
    case typeid_of(Visual_Shader_Node_Texture): return visual_shader_node_texture_name_ref()
    case typeid_of(Visual_Shader_Node_Texture2d_Array): return visual_shader_node_texture2d_array_name_ref()
    case typeid_of(Visual_Shader_Node_Texture2d_Array_Parameter): return visual_shader_node_texture2d_array_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Texture2d_Parameter): return visual_shader_node_texture2d_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Texture3d): return visual_shader_node_texture3d_name_ref()
    case typeid_of(Visual_Shader_Node_Texture3d_Parameter): return visual_shader_node_texture3d_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Texture_Parameter): return visual_shader_node_texture_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Texture_Parameter_Triplanar): return visual_shader_node_texture_parameter_triplanar_name_ref()
    case typeid_of(Visual_Shader_Node_Texture_Sdf): return visual_shader_node_texture_sdf_name_ref()
    case typeid_of(Visual_Shader_Node_Texture_Sdf_Normal): return visual_shader_node_texture_sdf_normal_name_ref()
    case typeid_of(Visual_Shader_Node_Transform_Compose): return visual_shader_node_transform_compose_name_ref()
    case typeid_of(Visual_Shader_Node_Transform_Constant): return visual_shader_node_transform_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Transform_Decompose): return visual_shader_node_transform_decompose_name_ref()
    case typeid_of(Visual_Shader_Node_Transform_Func): return visual_shader_node_transform_func_name_ref()
    case typeid_of(Visual_Shader_Node_Transform_Op): return visual_shader_node_transform_op_name_ref()
    case typeid_of(Visual_Shader_Node_Transform_Parameter): return visual_shader_node_transform_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Transform_Vec_Mult): return visual_shader_node_transform_vec_mult_name_ref()
    case typeid_of(Visual_Shader_Node_U_Int_Constant): return visual_shader_node_u_int_constant_name_ref()
    case typeid_of(Visual_Shader_Node_U_Int_Func): return visual_shader_node_u_int_func_name_ref()
    case typeid_of(Visual_Shader_Node_U_Int_Op): return visual_shader_node_u_int_op_name_ref()
    case typeid_of(Visual_Shader_Node_U_Int_Parameter): return visual_shader_node_u_int_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Uv_Func): return visual_shader_node_uv_func_name_ref()
    case typeid_of(Visual_Shader_Node_Uv_Polar_Coord): return visual_shader_node_uv_polar_coord_name_ref()
    case typeid_of(Visual_Shader_Node_Varying): return visual_shader_node_varying_name_ref()
    case typeid_of(Visual_Shader_Node_Varying_Getter): return visual_shader_node_varying_getter_name_ref()
    case typeid_of(Visual_Shader_Node_Varying_Setter): return visual_shader_node_varying_setter_name_ref()
    case typeid_of(Visual_Shader_Node_Vec2_Constant): return visual_shader_node_vec2_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Vec2_Parameter): return visual_shader_node_vec2_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Vec3_Constant): return visual_shader_node_vec3_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Vec3_Parameter): return visual_shader_node_vec3_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Vec4_Constant): return visual_shader_node_vec4_constant_name_ref()
    case typeid_of(Visual_Shader_Node_Vec4_Parameter): return visual_shader_node_vec4_parameter_name_ref()
    case typeid_of(Visual_Shader_Node_Vector_Base): return visual_shader_node_vector_base_name_ref()
    case typeid_of(Visual_Shader_Node_Vector_Compose): return visual_shader_node_vector_compose_name_ref()
    case typeid_of(Visual_Shader_Node_Vector_Decompose): return visual_shader_node_vector_decompose_name_ref()
    case typeid_of(Visual_Shader_Node_Vector_Distance): return visual_shader_node_vector_distance_name_ref()
    case typeid_of(Visual_Shader_Node_Vector_Func): return visual_shader_node_vector_func_name_ref()
    case typeid_of(Visual_Shader_Node_Vector_Len): return visual_shader_node_vector_len_name_ref()
    case typeid_of(Visual_Shader_Node_Vector_Op): return visual_shader_node_vector_op_name_ref()
    case typeid_of(Visual_Shader_Node_Vector_Refract): return visual_shader_node_vector_refract_name_ref()
    case typeid_of(Visual_Shader_Node_World_Position_From_Depth): return visual_shader_node_world_position_from_depth_name_ref()
    case typeid_of(Voxel_Gi): return voxel_gi_name_ref()
    case typeid_of(Voxel_Gi_Data): return voxel_gi_data_name_ref()
    case typeid_of(Weak_Ref): return weak_ref_name_ref()
    case typeid_of(Web_Rtc_Data_Channel): return web_rtc_data_channel_name_ref()
    case typeid_of(Web_Rtc_Data_Channel_Extension): return web_rtc_data_channel_extension_name_ref()
    case typeid_of(Web_Rtc_Multiplayer_Peer): return web_rtc_multiplayer_peer_name_ref()
    case typeid_of(Web_Rtc_Peer_Connection): return web_rtc_peer_connection_name_ref()
    case typeid_of(Web_Rtc_Peer_Connection_Extension): return web_rtc_peer_connection_extension_name_ref()
    case typeid_of(Web_Socket_Multiplayer_Peer): return web_socket_multiplayer_peer_name_ref()
    case typeid_of(Web_Socket_Peer): return web_socket_peer_name_ref()
    case typeid_of(Web_Xr_Interface): return web_xr_interface_name_ref()
    case typeid_of(Window): return window_name_ref()
    case typeid_of(Worker_Thread_Pool): return worker_thread_pool_name_ref()
    case typeid_of(World2d): return world2d_name_ref()
    case typeid_of(World3d): return world3d_name_ref()
    case typeid_of(World_Boundary_Shape2d): return world_boundary_shape2d_name_ref()
    case typeid_of(World_Boundary_Shape3d): return world_boundary_shape3d_name_ref()
    case typeid_of(World_Environment): return world_environment_name_ref()
    case typeid_of(X509_Certificate): return x509_certificate_name_ref()
    case typeid_of(Xml_Parser): return xml_parser_name_ref()
    case typeid_of(Xr_Anchor3d): return xr_anchor3d_name_ref()
    case typeid_of(Xr_Body_Modifier3d): return xr_body_modifier3d_name_ref()
    case typeid_of(Xr_Body_Tracker): return xr_body_tracker_name_ref()
    case typeid_of(Xr_Camera3d): return xr_camera3d_name_ref()
    case typeid_of(Xr_Controller3d): return xr_controller3d_name_ref()
    case typeid_of(Xr_Controller_Tracker): return xr_controller_tracker_name_ref()
    case typeid_of(Xr_Face_Modifier3d): return xr_face_modifier3d_name_ref()
    case typeid_of(Xr_Face_Tracker): return xr_face_tracker_name_ref()
    case typeid_of(Xr_Hand_Modifier3d): return xr_hand_modifier3d_name_ref()
    case typeid_of(Xr_Hand_Tracker): return xr_hand_tracker_name_ref()
    case typeid_of(Xr_Interface): return xr_interface_name_ref()
    case typeid_of(Xr_Interface_Extension): return xr_interface_extension_name_ref()
    case typeid_of(Xr_Node3d): return xr_node3d_name_ref()
    case typeid_of(Xr_Origin3d): return xr_origin3d_name_ref()
    case typeid_of(Xr_Pose): return xr_pose_name_ref()
    case typeid_of(Xr_Positional_Tracker): return xr_positional_tracker_name_ref()
    case typeid_of(Xr_Server): return xr_server_name_ref()
    case typeid_of(Xr_Tracker): return xr_tracker_name_ref()
    case typeid_of(Xrvrs): return xrvrs_name_ref()
    case typeid_of(Zip_Packer): return zip_packer_name_ref()
    case typeid_of(Zip_Reader): return zip_reader_name_ref()
    }
    return nil
}

@(private="file")
__sin_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__cos_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__tan_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__sinh_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__cosh_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__tanh_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__asin_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__acos_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__atan_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__atan2_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__asinh_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__acosh_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__atanh_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__sqrt_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__fmod_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__fposmod_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__posmod_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__floor_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__floorf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__floori_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__ceil_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__ceilf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__ceili_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__round_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__roundf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__roundi_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__abs_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__absf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__absi_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__sign_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__signf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__signi_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__snapped_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__snappedf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__snappedi_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__pow_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__log_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__exp_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__is_nan_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__is_inf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__is_equal_approx_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__is_zero_approx_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__is_finite_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__ease_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__step_decimals_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__lerp_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__lerpf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__cubic_interpolate_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__cubic_interpolate_angle_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__cubic_interpolate_in_time_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__cubic_interpolate_angle_in_time_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__bezier_interpolate_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__bezier_derivative_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__angle_difference_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__lerp_angle_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__inverse_lerp_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__remap_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__smoothstep_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__move_toward_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__rotate_toward_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__deg_to_rad_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__rad_to_deg_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__linear_to_db_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__db_to_linear_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__wrap_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__wrapi_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__wrapf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__max_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__maxi_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__maxf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__min_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__mini_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__minf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__clamp_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__clampi_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__clampf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__nearest_po2_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__pingpong_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__randomize_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__randi_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__randf_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__randi_range_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__randf_range_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__randfn_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__seed_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__rand_from_seed_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__weakref_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__typeof_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__type_convert_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__str_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__error_string_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__type_string_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__print_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__print_rich_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__printerr_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__printt_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__prints_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__printraw_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__print_verbose_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__push_error_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__push_warning_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__var_to_str_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__str_to_var_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__var_to_bytes_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__bytes_to_var_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__var_to_bytes_with_objects_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__bytes_to_var_with_objects_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__hash_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__instance_from_id_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__is_instance_id_valid_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__is_instance_valid_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__rid_allocate_id_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__rid_from_int64_ptr: __bindgen_gde.PtrUtilityFunction
@(private="file")
__is_same_ptr: __bindgen_gde.PtrUtilityFunction

@(private="file")
__Performance_name: String_Name
@(private="file")
__Engine_name: String_Name
@(private="file")
__Project_Settings_name: String_Name
@(private="file")
__Os_name: String_Name
@(private="file")
__Time_name: String_Name
@(private="file")
__Class_Db_name: String_Name
@(private="file")
__Text_Server_Manager_name: String_Name
@(private="file")
__Navigation_Server2d_Manager_name: String_Name
@(private="file")
__Physics_Server2d_Manager_name: String_Name
@(private="file")
__Navigation_Server3d_Manager_name: String_Name
@(private="file")
__Physics_Server3d_Manager_name: String_Name
@(private="file")
__Navigation_Mesh_Generator_name: String_Name
@(private="file")
__Ip_name: String_Name
@(private="file")
__Geometry2d_name: String_Name
@(private="file")
__Geometry3d_name: String_Name
@(private="file")
__Resource_Loader_name: String_Name
@(private="file")
__Resource_Saver_name: String_Name
@(private="file")
__Marshalls_name: String_Name
@(private="file")
__Translation_Server_name: String_Name
@(private="file")
__Input_name: String_Name
@(private="file")
__Input_Map_name: String_Name
@(private="file")
__Engine_Debugger_name: String_Name
@(private="file")
__Gd_Extension_Manager_name: String_Name
@(private="file")
__Resource_Uid_name: String_Name
@(private="file")
__Worker_Thread_Pool_name: String_Name
@(private="file")
__Theme_Db_name: String_Name
@(private="file")
__Texture_Streaming_name: String_Name
@(private="file")
__Editor_Interface_name: String_Name
@(private="file")
__Gd_Script_Language_Protocol_name: String_Name
@(private="file")
__Java_Class_Wrapper_name: String_Name
@(private="file")
__Java_Script_Bridge_name: String_Name
@(private="file")
__Accessibility_Server_name: String_Name
@(private="file")
__Audio_Server_name: String_Name
@(private="file")
__Camera_Server_name: String_Name
@(private="file")
__Display_Server_name: String_Name
@(private="file")
__Native_Menu_name: String_Name
@(private="file")
__Rendering_Server_name: String_Name
@(private="file")
__Navigation_Server2d_name: String_Name
@(private="file")
__Navigation_Server3d_name: String_Name
@(private="file")
__Physics_Server2d_name: String_Name
@(private="file")
__Physics_Server3d_name: String_Name
@(private="file")
__Xr_Server_name: String_Name