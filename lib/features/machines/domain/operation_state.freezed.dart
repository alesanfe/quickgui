// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'operation_state.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$OperationState<T> {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OperationState<T>);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'OperationState<$T>()';
}


}

/// @nodoc
class $OperationStateCopyWith<T,$Res>  {
$OperationStateCopyWith(OperationState<T> _, $Res Function(OperationState<T>) __);
}


/// Adds pattern-matching-related methods to [OperationState].
extension OperationStatePatterns<T> on OperationState<T> {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( OpIdle<T> value)?  idle,TResult Function( OpValidating<T> value)?  validating,TResult Function( OpWaiting<T> value)?  waitingForConfirmation,TResult Function( OpRunning<T> value)?  running,TResult Function( OpCancelling<T> value)?  cancelling,TResult Function( OpCancelled<T> value)?  cancelled,TResult Function( OpSucceeded<T> value)?  succeeded,TResult Function( OpFailed<T> value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case OpIdle() when idle != null:
return idle(_that);case OpValidating() when validating != null:
return validating(_that);case OpWaiting() when waitingForConfirmation != null:
return waitingForConfirmation(_that);case OpRunning() when running != null:
return running(_that);case OpCancelling() when cancelling != null:
return cancelling(_that);case OpCancelled() when cancelled != null:
return cancelled(_that);case OpSucceeded() when succeeded != null:
return succeeded(_that);case OpFailed() when failed != null:
return failed(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( OpIdle<T> value)  idle,required TResult Function( OpValidating<T> value)  validating,required TResult Function( OpWaiting<T> value)  waitingForConfirmation,required TResult Function( OpRunning<T> value)  running,required TResult Function( OpCancelling<T> value)  cancelling,required TResult Function( OpCancelled<T> value)  cancelled,required TResult Function( OpSucceeded<T> value)  succeeded,required TResult Function( OpFailed<T> value)  failed,}){
final _that = this;
switch (_that) {
case OpIdle():
return idle(_that);case OpValidating():
return validating(_that);case OpWaiting():
return waitingForConfirmation(_that);case OpRunning():
return running(_that);case OpCancelling():
return cancelling(_that);case OpCancelled():
return cancelled(_that);case OpSucceeded():
return succeeded(_that);case OpFailed():
return failed(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( OpIdle<T> value)?  idle,TResult? Function( OpValidating<T> value)?  validating,TResult? Function( OpWaiting<T> value)?  waitingForConfirmation,TResult? Function( OpRunning<T> value)?  running,TResult? Function( OpCancelling<T> value)?  cancelling,TResult? Function( OpCancelled<T> value)?  cancelled,TResult? Function( OpSucceeded<T> value)?  succeeded,TResult? Function( OpFailed<T> value)?  failed,}){
final _that = this;
switch (_that) {
case OpIdle() when idle != null:
return idle(_that);case OpValidating() when validating != null:
return validating(_that);case OpWaiting() when waitingForConfirmation != null:
return waitingForConfirmation(_that);case OpRunning() when running != null:
return running(_that);case OpCancelling() when cancelling != null:
return cancelling(_that);case OpCancelled() when cancelled != null:
return cancelled(_that);case OpSucceeded() when succeeded != null:
return succeeded(_that);case OpFailed() when failed != null:
return failed(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  idle,TResult Function()?  validating,TResult Function()?  waitingForConfirmation,TResult Function( double? progress)?  running,TResult Function()?  cancelling,TResult Function()?  cancelled,TResult Function( T value)?  succeeded,TResult Function( String code,  String message)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case OpIdle() when idle != null:
return idle();case OpValidating() when validating != null:
return validating();case OpWaiting() when waitingForConfirmation != null:
return waitingForConfirmation();case OpRunning() when running != null:
return running(_that.progress);case OpCancelling() when cancelling != null:
return cancelling();case OpCancelled() when cancelled != null:
return cancelled();case OpSucceeded() when succeeded != null:
return succeeded(_that.value);case OpFailed() when failed != null:
return failed(_that.code,_that.message);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  idle,required TResult Function()  validating,required TResult Function()  waitingForConfirmation,required TResult Function( double? progress)  running,required TResult Function()  cancelling,required TResult Function()  cancelled,required TResult Function( T value)  succeeded,required TResult Function( String code,  String message)  failed,}) {final _that = this;
switch (_that) {
case OpIdle():
return idle();case OpValidating():
return validating();case OpWaiting():
return waitingForConfirmation();case OpRunning():
return running(_that.progress);case OpCancelling():
return cancelling();case OpCancelled():
return cancelled();case OpSucceeded():
return succeeded(_that.value);case OpFailed():
return failed(_that.code,_that.message);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  idle,TResult? Function()?  validating,TResult? Function()?  waitingForConfirmation,TResult? Function( double? progress)?  running,TResult? Function()?  cancelling,TResult? Function()?  cancelled,TResult? Function( T value)?  succeeded,TResult? Function( String code,  String message)?  failed,}) {final _that = this;
switch (_that) {
case OpIdle() when idle != null:
return idle();case OpValidating() when validating != null:
return validating();case OpWaiting() when waitingForConfirmation != null:
return waitingForConfirmation();case OpRunning() when running != null:
return running(_that.progress);case OpCancelling() when cancelling != null:
return cancelling();case OpCancelled() when cancelled != null:
return cancelled();case OpSucceeded() when succeeded != null:
return succeeded(_that.value);case OpFailed() when failed != null:
return failed(_that.code,_that.message);case _:
  return null;

}
}

}

/// @nodoc


class OpIdle<T> implements OperationState<T> {
  const OpIdle();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OpIdle<T>);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'OperationState<$T>.idle()';
}


}




/// @nodoc


class OpValidating<T> implements OperationState<T> {
  const OpValidating();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OpValidating<T>);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'OperationState<$T>.validating()';
}


}




/// @nodoc


class OpWaiting<T> implements OperationState<T> {
  const OpWaiting();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OpWaiting<T>);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'OperationState<$T>.waitingForConfirmation()';
}


}




/// @nodoc


class OpRunning<T> implements OperationState<T> {
  const OpRunning({this.progress});
  

 final  double? progress;

/// Create a copy of OperationState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$OpRunningCopyWith<T, OpRunning<T>> get copyWith => _$OpRunningCopyWithImpl<T, OpRunning<T>>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OpRunning<T>&&(identical(other.progress, progress) || other.progress == progress));
}


@override
int get hashCode => Object.hash(runtimeType,progress);

@override
String toString() {
  return 'OperationState<$T>.running(progress: $progress)';
}


}

/// @nodoc
abstract mixin class $OpRunningCopyWith<T,$Res> implements $OperationStateCopyWith<T, $Res> {
  factory $OpRunningCopyWith(OpRunning<T> value, $Res Function(OpRunning<T>) _then) = _$OpRunningCopyWithImpl;
@useResult
$Res call({
 double? progress
});




}
/// @nodoc
class _$OpRunningCopyWithImpl<T,$Res>
    implements $OpRunningCopyWith<T, $Res> {
  _$OpRunningCopyWithImpl(this._self, this._then);

  final OpRunning<T> _self;
  final $Res Function(OpRunning<T>) _then;

/// Create a copy of OperationState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? progress = freezed,}) {
  return _then(OpRunning<T>(
progress: freezed == progress ? _self.progress : progress // ignore: cast_nullable_to_non_nullable
as double?,
  ));
}


}

/// @nodoc


class OpCancelling<T> implements OperationState<T> {
  const OpCancelling();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OpCancelling<T>);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'OperationState<$T>.cancelling()';
}


}




/// @nodoc


class OpCancelled<T> implements OperationState<T> {
  const OpCancelled();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OpCancelled<T>);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'OperationState<$T>.cancelled()';
}


}




/// @nodoc


class OpSucceeded<T> implements OperationState<T> {
  const OpSucceeded(this.value);
  

 final  T value;

/// Create a copy of OperationState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$OpSucceededCopyWith<T, OpSucceeded<T>> get copyWith => _$OpSucceededCopyWithImpl<T, OpSucceeded<T>>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OpSucceeded<T>&&const DeepCollectionEquality().equals(other.value, value));
}


@override
int get hashCode => Object.hash(runtimeType,const DeepCollectionEquality().hash(value));

@override
String toString() {
  return 'OperationState<$T>.succeeded(value: $value)';
}


}

/// @nodoc
abstract mixin class $OpSucceededCopyWith<T,$Res> implements $OperationStateCopyWith<T, $Res> {
  factory $OpSucceededCopyWith(OpSucceeded<T> value, $Res Function(OpSucceeded<T>) _then) = _$OpSucceededCopyWithImpl;
@useResult
$Res call({
 T value
});




}
/// @nodoc
class _$OpSucceededCopyWithImpl<T,$Res>
    implements $OpSucceededCopyWith<T, $Res> {
  _$OpSucceededCopyWithImpl(this._self, this._then);

  final OpSucceeded<T> _self;
  final $Res Function(OpSucceeded<T>) _then;

/// Create a copy of OperationState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? value = freezed,}) {
  return _then(OpSucceeded<T>(
freezed == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as T,
  ));
}


}

/// @nodoc


class OpFailed<T> implements OperationState<T> {
  const OpFailed(this.code, this.message);
  

 final  String code;
 final  String message;

/// Create a copy of OperationState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$OpFailedCopyWith<T, OpFailed<T>> get copyWith => _$OpFailedCopyWithImpl<T, OpFailed<T>>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OpFailed<T>&&(identical(other.code, code) || other.code == code)&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode => Object.hash(runtimeType,code,message);

@override
String toString() {
  return 'OperationState<$T>.failed(code: $code, message: $message)';
}


}

/// @nodoc
abstract mixin class $OpFailedCopyWith<T,$Res> implements $OperationStateCopyWith<T, $Res> {
  factory $OpFailedCopyWith(OpFailed<T> value, $Res Function(OpFailed<T>) _then) = _$OpFailedCopyWithImpl;
@useResult
$Res call({
 String code, String message
});




}
/// @nodoc
class _$OpFailedCopyWithImpl<T,$Res>
    implements $OpFailedCopyWith<T, $Res> {
  _$OpFailedCopyWithImpl(this._self, this._then);

  final OpFailed<T> _self;
  final $Res Function(OpFailed<T>) _then;

/// Create a copy of OperationState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? code = null,Object? message = null,}) {
  return _then(OpFailed<T>(
null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
