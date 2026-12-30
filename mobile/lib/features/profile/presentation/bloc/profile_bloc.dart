import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/widgets/ad_banner.dart';
import '../../../premium/data/services/purchase_service.dart';
import '../../domain/repositories/profile_repository.dart';
import 'profile_event.dart';
import 'profile_state.dart';

class ProfileBloc extends Bloc<ProfileEvent, ProfileState> {
  final ProfileRepository repository;
  StreamSubscription? _premiumSubscription;
  bool _isProfileInFlight = false;

  ProfileBloc({required this.repository}) : super(ProfileInitial()) {
    on<LoadProfile>(_onLoadProfile, transformer: droppable());
    on<UpdateProfileEvent>(_onUpdateProfile);
    on<CheckOnboardingStatus>(_onCheckOnboardingStatus);
    on<CompleteOnboardingEvent>(_onCompleteOnboarding);
    on<UpdatePremiumStatus>(_onUpdatePremiumStatus);
    on<ResetProfileEvent>((event, emit) {
      _isProfileInFlight = false;
      emit(ProfileInitial());
    });

    _premiumSubscription = PurchaseService.instance.premiumStream.listen((isPremium) {
      add(UpdatePremiumStatus(isPremium));
    });
  }

  @override
  void onChange(Change<ProfileState> change) {
    super.onChange(change);
    final next = change.nextState;
    if (next is ProfileLoaded) {
      AdMobInterstitialHelper.accountCreatedAt =
          DateTime.tryParse(next.user['createdAt']?.toString() ?? '');
    } else if (next is ProfileInitial) {
      AdMobInterstitialHelper.accountCreatedAt = null;
    }
  }

  Future<void> _onLoadProfile(
    LoadProfile event,
    Emitter<ProfileState> emit,
  ) async {
    _isProfileInFlight = true;

    try {
      // 1. Instantly check local cache first for 0ms startup
      final cachedUser = await repository.getCachedUserProfile();
      final localOnboarding = await repository.isOnboardingCompleted();

      if (cachedUser != null) {
        final ageVal = cachedUser['age'];
        final weightVal = cachedUser['weightKg'];
        final heightVal = cachedUser['heightCm'];
        final bool isCompleted = localOnboarding || (ageVal != null && weightVal != null && heightVal != null);

        emit(ProfileLoaded(
          user: cachedUser,
          isOnboardingCompleted: isCompleted,
        ));
      } else {
        if (state is! ProfileLoaded) {
          emit(ProfileLoading());
        }
      }

      // 2. Fetch fresh user profile from backend asynchronously
      final profileResult = await repository.fetchUserProfile();

      profileResult.fold(
        (failure) {
          if (state is! ProfileLoaded) {
            emit(ProfileFailure(failure.message));
          }
        },
        (user) {
          final ageVal = user['age'];
          final weightVal = user['weightKg'];
          final heightVal = user['heightCm'];
          final userId = user['id'] as String? ?? '';
          
          final bool isDbPremium = user['isPremium'] == true;
          ApiClient().saveIsPremium(isDbPremium);
          PurchaseService.instance.setMockPremiumStatus(isDbPremium);

          if (userId.isNotEmpty) {
            unawaited(PurchaseService.instance.logIn(userId));
          } else {
            unawaited(PurchaseService.instance.syncCustomerInfoOnLaunch());
          }

          final bool actuallyCompleted =
              (ageVal != null && weightVal != null && heightVal != null);

          repository.setOnboardingCompleted(actuallyCompleted);

          emit(ProfileLoaded(
            user: user,
            isOnboardingCompleted: actuallyCompleted,
          ));
        },
      );
    } finally {
      _isProfileInFlight = false;
    }
  }

  Future<void> _onUpdateProfile(
    UpdateProfileEvent event,
    Emitter<ProfileState> emit,
  ) async {
    if (state is! ProfileLoaded) {
      emit(ProfileLoading());
    }
    final result = await repository.updateProfile(
      name: event.name,
      age: event.age,
      weightKg: event.weightKg,
      heightCm: event.heightCm,
      targetWeightKg: event.targetWeightKg,
      gender: event.gender,
      activityLevel: event.activityLevel,
      goal: event.goal,
      trainingExperience: event.trainingExperience,
      dailyCalorieGoal: event.dailyCalorieGoal,
      dailyProteinGoal: event.dailyProteinGoal,
      dailyCarbsGoal: event.dailyCarbsGoal,
      dailyFatsGoal: event.dailyFatsGoal,
      dailyWaterGoalMl: event.dailyWaterGoalMl,
      language: event.language,
    );

    await result.fold(
      (failure) async => emit(ProfileFailure(failure.message)),
      (response) async {
        final user = response['user'] as Map<String, dynamic>;
        await repository.setOnboardingCompleted(true);

        emit(ProfileLoaded(
          user: user,
          isOnboardingCompleted: true,
        ));
      },
    );
  }

  Future<void> _onCheckOnboardingStatus(
    CheckOnboardingStatus event,
    Emitter<ProfileState> emit,
  ) async {
    final isCompleted = await repository.isOnboardingCompleted();
    emit(OnboardingStatusChecked(isCompleted));
  }

  Future<void> _onCompleteOnboarding(
    CompleteOnboardingEvent event,
    Emitter<ProfileState> emit,
  ) async {
    await repository.setOnboardingCompleted(true);
    final currentState = state;
    if (currentState is ProfileLoaded) {
      emit(ProfileLoaded(
        user: currentState.user,
        isOnboardingCompleted: true,
      ));
    } else if (currentState is ProfileUpdateSuccess) {
      emit(ProfileLoaded(
        user: currentState.user,
        isOnboardingCompleted: true,
      ));
    } else {
      final result = await repository.fetchUserProfile();
      result.fold(
        (failure) => emit(ProfileFailure(failure.message)),
        (user) => emit(ProfileLoaded(
          user: user,
          isOnboardingCompleted: true,
        )),
      );
    }
  }

  void _onUpdatePremiumStatus(
    UpdatePremiumStatus event,
    Emitter<ProfileState> emit,
  ) {
    unawaited(ApiClient().saveIsPremium(event.isPremium));
    final currentState = state;
    if (currentState is ProfileLoaded) {
      if (currentState.user['isPremium'] == event.isPremium) return;
      final updatedUser = Map<String, dynamic>.from(currentState.user);
      updatedUser['isPremium'] = event.isPremium;
      unawaited(repository.cacheUserProfile(updatedUser));
      emit(ProfileLoaded(
        user: updatedUser,
        isOnboardingCompleted: currentState.isOnboardingCompleted,
      ));
    }
  }

  @override
  Future<void> close() {
    _premiumSubscription?.cancel();
    return super.close();
  }
}
